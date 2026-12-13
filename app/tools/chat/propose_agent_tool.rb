class Chat::ProposeAgentTool < RubyLLM::Tool
  def self.tool_name = "propose_agent"

  def initialize(chat)
    @chat = chat
    @draft = Agent::Draft.new(chat.creator)
  end

  def description
    <<~TEXT
      Proposes an agent: an AI worker that does a recurring job on its own, on a schedule, when an email arrives, or when
      a tool shows something new. Use it when the person describes work that repeats. The person sees one card with the
      agent's name, when it runs, its tools and its instructions, and the agent is saved only if they approve it.
      The agent works out the steps on each run from its instructions, so write them as plain prose, not a workflow.
      Fill the fields by these rules (in English):
      #{Agent::Draft::FIELD_RULES}
      #{@draft.choices}
    TEXT
  end

  def parameters_schema
    { type: "object", additionalProperties: false, required: %w[ name instructions trigger ], properties: @draft.properties }
  end

  def requires_approval?(tool_call)
    @draft.unreachable_in(tool_call.arguments).nil?
  end

  def execute(tool_call:, **arguments)
    proposal = @chat.tool_calls.find_by(tool_call_id: tool_call.id)
    adopted = Agent.find_by(proposal: proposal) if proposal

    if problem = @draft.unreachable_in(arguments)
      { error: "Agent not proposed: #{problem} Use only the ids in the lists." }
    elsif adopted
      Agent::Proposal.settled(adopted, edited: true)
    elsif (agent = @draft.agent_from(arguments)).update(proposal: proposal)
      Agent::Proposal.settled(agent)
    else
      { error: "Couldn’t set up the agent: #{agent.errors.full_messages.to_sentence}" }
    end
  end
end
