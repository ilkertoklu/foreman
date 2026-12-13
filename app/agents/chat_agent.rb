class ChatAgent < ApplicationAgent
  CODE_EXECUTION = { languages: [ :python ], virtualenv: ENV.fetch("SANDBOX_PYTHON") { File.join(Dir.home, ".cache/foreman/sandbox-python") } }.freeze

  instructions(persist: false) { prompt "instructions" }

  tools do
    [ Chat::WebPageTool.new,
      *([ Chat::SearchChatsTool.new(chat), Chat::ReadChatTool.new(chat) ] if chat.recalls_other_chats?),
      Chat::AskPersonTool.new,
      (Chat::ProposeAgentTool.new(chat) unless chat.runs_an_agent?),
      (Chat::ConnectServiceTool.new(chat) if chat.offers_connecting?),
      (Chat::RememberTool.new(chat) if chat.remembers?),
      (Chat::TeamsAgentTool.new(chat.asked_teams_place) if chat.asked_teams_place) ]
  end

  mcp { chat.connections.map { it.mcp(chat: chat) } }

  provider_tools { [ :web_search ] if chat.searches_web? }

  caching

  file_store tools: :read

  before_request { chat.charge_and_check_credits }
  before_request { |payload| Chat::TemplateMarkers.escape(payload, model: chat.to_llm.model) }

  before_tool_call do |tool_call|
    mark_change(tool_call)
    chat.broadcast_turn
  end

  around_tool_call { |tool_call, &run| Current.set(tool_call_id: tool_call.id, &run) }

  after_message { |message| chat.message_added(message) }

  def self.find(...)
    super.tap do |chat|
      chat.with_code_execution(**CODE_EXECUTION, mounts: -> { chat.document_template_folders }) if chat.runs_code?
      chat.with_thinking(effort: chat.thinking_effort.to_sym) if chat.thinking_effort
    end
  end

  private
    def mark_change(tool_call)
      tool, source = chat.to_llm.tools[tool_call.name.to_sym], chat.tool_source(tool_call.name)
      return unless tool && source && !tool.read_only?

      if chat.rehearsal?
        unasked_call(tool_call).update_all(rehearsed: true)
      elsif !chat.asks_approval_for?(source, tool)
        unasked_call(tool_call).update_all(changed_without_asking: true)
      end
    end

    def unasked_call(tool_call)
      chat.tool_calls.where(tool_call_id: tool_call.id, approval: nil)
    end
end
