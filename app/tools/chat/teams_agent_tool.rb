class Chat::TeamsAgentTool < RubyLLM::Tool
  NEW_AGENT = "new"

  def self.tool_name = "choose_teams_agent"

  def self.choice_for(agent, tool_call)
    Array(tool_call.arguments["agents"]).any? { it["id"] == agent.id.to_s } ? agent.id.to_s : NEW_AGENT
  end

  description "Asks the account owner which shared agent answers when someone mentions Foreman in Microsoft Teams."

  parameters(
    type: "object", additionalProperties: false, required: %w[ agents ],
    properties: {
      agents: {
        type: "array", description: "The shared agents to offer.",
        items: { type: "object", additionalProperties: false, required: %w[ id name ], properties: { id: { type: "string" }, name: { type: "string" } } }
      }
    }
  )

  def initialize(place)
    @place = place
  end

  def execute(agents:)
    choices = agents.to_h { [ it["id"].to_s, it["name"].to_s ] }.merge(NEW_AGENT => "New agent")
    chosen = ask(TeamsPlace::QUESTION, choices: choices)

    if chosen && chosen != NEW_AGENT && (agent = @place.shared_agents.find_by(id: chosen))
      @place.update!(agent: agent)
    end

    halt @place.reload.agent ? "#{@place.agent.name} now answers in Teams." : "No agent answers in Teams yet."
  end
end
