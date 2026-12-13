module OfflineOAuthTestHelper
  class OfflineOAuth < Integration
    Server = Struct.new(:connection) do
      def authorization_url(redirect_uri:) = "https://auth.example.com/authorize?redirect_uri=#{CGI.escape(redirect_uri)}"
      def authorize(params)
        connection.connected! if params["code"] == "used"
        params["code"] == "good" || raise(RubyLLM::MCP::Error, "invalid_grant")
      end
      def deauthorize = self
      def tools = []
    end

    def oauth_ready? = true
    def mcp_for(connection, chat: nil) = self.class::Server.new(connection)
  end

  class UnreachableOAuth < OfflineOAuth
    class Server < OfflineOAuth::Server
      def authorization_url(redirect_uri:) = raise(Faraday::ConnectionFailed, "auth.example.com is down")
    end
  end

  class StraightBackOAuth < OfflineOAuth
    class Server < OfflineOAuth::Server
      def authorization_url(redirect_uri:) = "#{redirect_uri}?code=good&state=s"
    end
  end

  def connect_offline(key, name, type: OfflineOAuth)
    Integration.register key, type: type, name: name, description: "Test"
    yield if block_given?
  end

  def connect_unreachable(key, name, &)
    connect_offline(key, name, type: UnreachableOAuth, &)
  end

  def connect_straight_back(key, name, &)
    connect_offline(key, name, type: StraightBackOAuth, &)
  end
end
