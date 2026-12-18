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
    record_unasked_change(tool_call)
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
    def record_unasked_change(tool_call)
      tool, source = chat.to_llm.tools[tool_call.name.to_sym], chat.tool_source(tool_call.name)
      return if tool.nil? || source.nil? || tool.read_only? || chat.asks_approval_for?(source, tool)

      if (unasked = chat.tool_calls.find_by(tool_call_id: tool_call.id, approval: nil))
        Chat::UnaskedChange.find_or_create_by!(tool_call: unasked)
      end
    end
end
