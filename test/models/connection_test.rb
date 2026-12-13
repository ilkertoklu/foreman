require "test_helper"

class ConnectionTest < ActiveSupport::TestCase
  PROFILE = "https://profile.example/me"

  setup { @user = users(:amy_acme) }

  test "custom servers must be public https addresses" do
    {
      "http://93.184.216.34/mcp" => "must start with https://",
      "https://127.0.0.1/mcp" => "must point to a public server",
      "https://169.254.169.254/latest" => "must point to a public server",
      "https://10.0.0.5/mcp" => "must point to a public server",
      "https://[::1]/mcp" => "must point to a public server"
    }.each do |url, error|
      connection = @user.connections.new(integration_key: "custom", name: "X", url: url)
      assert_not connection.valid?, url
      assert_includes connection.errors[:url], error, url
    end

    assert @user.connections.new(integration_key: "custom", name: "X", url: "https://93.184.216.34/mcp", access_token: "t").valid?
    assert_not @user.connections.new(integration_key: "custom", name: "X", url: "https://[64:ff9b::a00:5]/mcp", access_token: "t").valid?
    assert @user.connections.new(integration_key: "custom", name: "X", url: "https://[2606:2800:220:1:248:1893:25c8:1946]/mcp", access_token: "t").valid?
  end

  test "a name that resolves to a private address is refused" do
    assert_not @user.connections.new(integration_key: "custom", name: "X", url: "https://localhost/mcp", access_token: "t").valid?

    resolving_every_name_to("fd00::5") do
      assert_not @user.connections.new(integration_key: "custom", name: "X", url: "https://internal.example/mcp", access_token: "t").valid?
    end
  end

  test "a custom server changed to plain http is refused at use time" do
    connection = @user.connections.create!(integration_key: "custom", name: "X", url: "https://93.184.216.34/mcp", access_token: "t", status: :connected)
    connection.update_column(:url, "http://93.184.216.34/mcp")

    assert_raises(ConnectionServer::Unreachable) { Connection.find(connection.id).mcp.tools }
  end

  test "custom servers need a token and never start OAuth discovery" do
    connection = @user.connections.new(integration_key: "custom", name: "X", url: "https://93.184.216.34/mcp")

    assert_not connection.valid?
    assert_not connection.uses_oauth?
  end

  test "a custom server whose address turned private is refused at use time" do
    connection = @user.connections.create!(integration_key: "custom", name: "X", url: "https://93.184.216.34/mcp", access_token: "t", status: :connected)
    connection.update_column(:url, "https://10.0.0.5/mcp")

    assert_raises(ConnectionServer::Unreachable) { Connection.find(connection.id).mcp.tools }
  end

  test "a custom server is reached at the address its name was checked at, so the name can't turn private in between" do
    connection = @user.connections.create!(integration_key: "custom", name: "X", url: "https://mcp.sample.example/mcp", access_token: "t", status: :connected)
    reached_at = []
    @stubs.post("/mcp") { reached_at << @stubs.ipaddr; [ 401, {}, "" ] }

    assert_raises(ConnectionServer::Refused) { Connection.find(connection.id).mcp.tools }
    assert_equal [ NameResolutionTestHelper::PUBLIC_ADDRESS_OF_SAMPLE_SITES ], reached_at
  end

  test "verify connects when the server answers" do
    connection = connect_fake_tools(@user)
    connection.update!(status: :pending)

    assert connection.verify
    assert connection.connected?
    assert_equal %w[ fake_tools_search_documents fake_tools_list_tickets fake_tools_create_ticket fake_tools_delete_ticket ],
      connection.mcp.tools.map(&:name)
  end

  test "a connection finds its server's tools by name and lists the ones that only read" do
    connection = connect_fake_tools(@user)

    assert_equal %w[ search_documents list_tickets ], connection.read_tools.map(&:server_name)
    assert_not connection.tool_named("create_ticket").read_only?
    assert_nil connection.tool_named("missing")
  end

  test "verify explains when the server can't be reached" do
    register_fake_integration :broken, name: "Broken", description: "Test", oauth: false, token: true,
      server: Class.new { def request(*, **) = raise(RubyLLM::MCP::Error, "connection refused") }.new
    connection = @user.connections.create!(integration_key: "broken", access_token: "x")

    assert_not connection.verify
    assert_match "Couldn’t reach the Broken server", connection.errors[:base].first
  end

  test "verify explains a server that never finishes answering" do
    register_fake_integration :slow, name: "Slow", description: "Test", oauth: false, token: true,
      server: Class.new {
        def request(*, **)
          raise Faraday::TimeoutError
        rescue Faraday::TimeoutError => error
          raise RubyLLM::ConnectionError.new(error.message, provider: "slow.example")
        end
      }.new
    connection = @user.connections.create!(integration_key: "slow", access_token: "x")

    assert_not connection.verify
    assert_equal "Couldn’t reach the Slow server: no answer within 60 seconds", connection.errors[:base].first
  end

  test "each chat gets its own server, whatever the connection was asked for before" do
    connection = @user.connections.create!(integration_key: "github", access_token: "t", status: :connected)
    chat = @user.chats.start("Plan", model: ChatModel.default_for(@user))

    assert_nil connection.mcp.chat
    assert_equal chat, connection.mcp(chat: chat).chat
  end

  test "a listed integration's tools take their server's titles" do
    register_fake_integration :github, name: "GitHub", description: "Test", oauth: false, token: true,
      server: FakeMCP.new.tool("list_issue_types", "Issue types.", title: "List the issue types", read_only: true) { "Bug" }
    connection = @user.connections.create!(integration_key: "github", access_token: "secret", status: :connected)

    connection.mcp.tools

    assert_equal "List the issue types", connection.reload.tool_title("github_list_issue_types")
  end

  test "access tokens are encrypted" do
    connection = connect_fake_tools(@user)
    raw = Connection.connection.select_value("SELECT access_token FROM connections WHERE id = #{connection.id}")

    assert_not_equal "secret", raw
    assert_equal "secret", connection.reload.access_token
  end

  test "a removed OAuth connection asks its server to forget the credentials it was given" do
    connection = @user.connections.create!(integration_key: "atlassian")
    other = @user.connections.create!(integration_key: "atlassian")
    [ connection, other ].each do |each|
      RubyLLM::ActiveRecord::MCPCredential.create!(key: "#{each.to_gid}@#{each.server_url}", owner: each, data: { "access_token" => "t" })
    end

    connection.destroy

    assert_equal [ other ], RubyLLM::ActiveRecord::MCPCredential.where(owner_type: "Connection").map(&:owner)
  end

  test "a removed token connection has no OAuth credentials to forget" do
    assert_no_difference -> { RubyLLM::ActiveRecord::MCPCredential.count } do
      connect_fake_tools(@user).destroy
    end
  end

  test "cleanup drops connections left pending on an OAuth page for a day" do
    abandoned = @user.connections.create!(integration_key: "atlassian", created_at: 2.days.ago)
    waiting = @user.connections.create!(integration_key: "hubspot")
    connected = connect_fake_tools(@user).tap { it.update!(created_at: 2.days.ago) }

    Connection.cleanup

    assert_not Connection.exists?(abandoned.id)
    assert Connection.exists?(waiting.id)
    assert Connection.exists?(connected.id)
  end

  test "connecting asks the service which account it is and keeps the answer" do
    register_a_service_that_names_its_account
    @stubs.get(PROFILE) do |env|
      assert_equal "Bearer secret", env.request_headers["Authorization"]
      [ 200, { "Content-Type" => "application/json" }, { user: { email: "amy@mail.example" } }.to_json ]
    end

    @connection.save!
    assert @connection.verify

    assert_equal "amy@mail.example", @connection.reload.signed_in_as
  end

  test "a connection made before the account was kept learns it on its next health check, and only then" do
    register_a_service_that_names_its_account
    @connection.update!(status: :connected)
    asked = 0
    @stubs.get(PROFILE) { asked += 1; [ 200, {}, { user: { email: "amy@mail.example" } }.to_json ] }

    assert @connection.check_health
    assert @connection.check_health

    assert_equal "amy@mail.example", @connection.reload.signed_in_as
    assert_equal 1, asked
  end

  test "a service that won't say which account it is leaves the connection connected without one" do
    register_a_service_that_names_its_account
    @stubs.get(PROFILE) { [ 403, {}, "forbidden" ] }

    @connection.save!
    assert @connection.verify

    assert @connection.reload.connected?
    assert_nil @connection.signed_in_as
  end

  private
    def register_a_service_that_names_its_account
      register_fake_integration :fake_profile, name: "Fake Mail", description: "Test", oauth: false, token: true, server: fake_tools,
        profile: [ PROFILE, "user", "email" ]
      @connection = users(:amy_acme).connections.new(integration_key: "fake_profile", access_token: "secret")
    end
end
