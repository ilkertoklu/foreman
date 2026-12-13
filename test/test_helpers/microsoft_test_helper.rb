module MicrosoftTestHelper
  private
    def connect_microsoft(user)
      authorize_microsoft user.connections.create!(integration_key: "microsoft")
    end

    def authorize_microsoft(connection, expires_in: 1.hour)
      connection.update!(status: :connected,
        microsoft_credentials: { "refresh_token" => "refresh", "tokens" => { "" => { "access_token" => "first", "expires_at" => expires_in.from_now.to_i } } })
      connection
    end
end
