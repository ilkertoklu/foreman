require_relative "fake_mcp"

module FakeToolsTestHelper
  extend ActiveSupport::Concern

  PRIVATE_HOST = "drive.corp.example"
  DISGUISED_LINKS = <<~MD
    Revenue rose: [upper](HTTPS://#{PRIVATE_HOST}/1) [entity](https&#58;//#{PRIVATE_HOST}/2) [escape](https\\://#{PRIVATE_HOST}/3) [named](https&colon;//#{PRIVATE_HOST}/8)
    www.#{PRIVATE_HOST}/4 Https://#{PRIVATE_HOST}/5 [ref][r] `https://#{PRIVATE_HOST}/7` <https://#{PRIVATE_HOST}/9> &#104;ttps://#{PRIVATE_HOST}/10

    [r]: <https://#{PRIVATE_HOST}/6>
  MD

  included do
    setup do
      @registered_integrations = Integration.send(:catalog).dup
      register_fake_tools
    end
    teardown do
      Integration.send(:catalog).replace(@registered_integrations)
      RubyLLM::MCP::Outages.clear
    end
  end

  def register_fake_integration(key, server:, type: Integration, **options)
    served = Class.new(type) do
      define_method(:serve) do |mcp, connection|
        super(mcp, connection)
        mcp.transport server
      end

      define_method(:tool_title) { |name, **titles| server.try(:title_of, name) || super(name, **titles) }
    end

    Integration.register key, type: served, **options
  end

  def fake_tools
    @fake_tools ||= FakeMCP.company_tools
  end

  def register_fake_tools
    register_fake_integration :fake_tools, name: "Fake Tools", description: "Test", oauth: false, token: true, server: fake_tools
  end

  def connect_fake_tools(user)
    user.connections.create!(integration_key: "fake_tools", access_token: "secret", status: :connected)
  end

  def fake_gitlab
    @fake_gitlab ||= FakeMCP.gitlab
  end

  def connect_fake_gitlab(user, key: :gitlab)
    register_fake_integration key, name: "GitLab", description: "Test", oauth: false, token: true, server: fake_gitlab
    user.connections.create!(integration_key: key.to_s, access_token: "secret", status: :connected)
  end

  def connection_tools(chat)
    offered_tools(chat) - Chat::BuiltInTool.names
  end

  def accept_every_sign_in
    Integration.find(:fake_tools).define_singleton_method(:authorization_for) { |_| Class.new { def authorize(*) = true }.new }
  end
end
