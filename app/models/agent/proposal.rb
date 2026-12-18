class Agent::Proposal
  attr_reader :tool_call, :chat

  def self.pending_for(user, id)
    tool_call = RubyLLM::ActiveRecord::ToolCall.where(name: Chat::ProposeAgentTool.tool_name, message: Message.where(chat: user.chats)).find_by(id: id)
    new(tool_call) if tool_call && tool_call.message.chat.awaiting_decision_on?(tool_call)
  end

  def self.settled(agent, edited: false)
    url = Rails.application.routes.url_helpers.agent_url(agent, script_name: agent.account.slug, **Rails.application.config.action_mailer.default_url_options)
    "Agent set up#{" (the person edited it in the form first)" if edited}: #{agent.name} · #{agent.trigger_summary}. Link: #{url}\n" \
      "Briefly tell the person it’s set up, with this link."
  end

  def initialize(tool_call)
    @tool_call, @chat = tool_call, tool_call.message.chat
  end

  def to_param
    tool_call.to_param
  end

  def agent
    @agent ||= Agent::Draft.new(chat.creator).agent_from(tool_call.arguments)
  end

  def summary
    "Set up the “#{agent.name}” agent"
  end

  def title
    agent.triggered_by_schedule? ? "#{summary}, #{agent.schedule_summary.downcase_first}" : summary
  end

  def adopted_agent_for(viewer)
    adopted = Agent.find_by(proposal: tool_call)
    adopted if adopted && (viewer ? Agent.visible_to(viewer).exists?(adopted.id) : seen_by_every_reader?(adopted))
  end

  def adopt(agent)
    if chat.awaiting_decision_on?(tool_call.reload) && agent.update(proposal: tool_call)
      approve.tap { |approved| agent.destroy unless approved }
    end
  rescue ActiveRecord::RecordNotUnique
    false
  end

  private
    def seen_by_every_reader?(agent)
      chat.project ? agent.project_id == chat.project_id : chat.agent.nil?
    end

    def approve
      chat.decide(tool_call, approved: true, by: chat.creator) || Decision.new(tool_call.reload, chat: chat).approved?
    end
end
