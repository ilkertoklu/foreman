class Chat::ConnectServiceTool < RubyLLM::Tool
  def self.tool_name = "connect_service"

  def initialize(chat)
    @chat = chat
  end

  def description
    <<~TEXT
      Shows the person a Connect button for one of their services, right in your answer. Use it when the question needs
      a service of theirs that isn't connected yet, instead of telling them to connect it in Settings. The work stops
      until they connect it; then this tool tells you so, the service's tools are yours from your next step, and you
      carry on with the question. If they'd rather not connect it, answer without it.
      Not connected yet: #{@chat.creator.unconnected_integrations.map { "#{it.key} (#{it.services.to_sentence})" }.join(", ").presence || "none"}.
    TEXT
  end

  def parameters_schema
    {
      type: "object", additionalProperties: false, required: %w[ service ],
      properties: { service: { type: "string", enum: Integration.connectable.map(&:key), description: "The service to connect." } }
    }
  end

  def execute(service:)
    integration = Integration.connectable.find { it.key == service }
    return { error: "#{service} isn’t a service that can be connected." } unless integration

    if @chat.connected_to?(integration) || ask("#{integration.name} needs to be connected", url: @chat.connecting_url(integration))
      connected_or_not(integration)
    else
      "#{integration.name} isn’t connected; the person didn’t want to connect it for now. Answer without it and say what’s missing."
    end
  end

  private
    def connected_or_not(integration)
      if (connection = @chat.creator.available_connections.find_by(integration_key: integration.key))
        "#{integration.name} is connected; its tools start with #{connection.tool_prefix}_ and you can use them from your next step. Carry on with the question using them."
      else
        "#{integration.name} isn’t connected. Answer without it and say what’s missing."
      end
    end
end
