module ConnectionAuthorizing
  private
    def send_to_authorize(connection, then_to: nil)
      authorization_url = connection.authorization_url(redirect_uri: connections_callback_url(script_name: ""))
      session[:connecting_id] = connection.id
      session[:after_connecting] = then_to
      redirect_to authorization_url, allow_other_host: true
    rescue RubyLLM::Error, Faraday::Error
      connection.destroy if connection.pending?
      redirect_to then_to || connections_path, alert: "#{connection.display_name} couldn’t connect. Try again in a few minutes."
    end

    def after_connecting(connection)
      session.delete(:after_connecting) || connections_url(script_name: connection.account.slug)
    end

    def connection_coming_back_from_authorization
      Current.identity.connections.awaiting_authorization.find(session.delete(:connecting_id))
    end
end
