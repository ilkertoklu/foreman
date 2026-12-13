module Chat::Connecting
  extend ActiveSupport::Concern

  class_methods do
    def continue_after_connecting(user)
      user.chats.waiting_for_approval.find_each(&:continue_with_connected_services)
    end
  end

  def offers_connecting?
    !runs_an_agent? && !acting_agent && (creator.unconnected_integrations.any? || unfinished_connect_calls.exists?)
  end

  def connected_to?(integration)
    creator.connection_to(integration.key).present?
  end

  def broken_connection_to(integration)
    creator.connections.connected.broken.find_by(integration_key: integration.key)
  end

  def connecting_url(integration)
    Rails.application.routes.url_helpers.connections_url(service: integration.key, anchor: "integration_#{Integration::Category::Service.new(integration.services.first, integration).key}",
      script_name: account.slug, **Rails.application.config.action_mailer.default_url_options)
  end

  def service_waiting_to_connect
    Integration.find(waiting_connect_calls.first.arguments["service"]) if waiting_connect_calls.any?
  end

  def continue_with_connected_services
    connected = creator.available_connections.pluck(:integration_key)
    waiting_connect_calls.each { answer_question(it, nil, by: creator) if connected.include?(it.arguments["service"]) }
  end

  private
    def waiting_connect_calls
      undecided_tool_calls.where(name: Chat::ConnectServiceTool.tool_name)
    end

    def unfinished_connect_calls
      tool_calls.where(name: Chat::ConnectServiceTool.tool_name, result_id: nil)
    end
end
