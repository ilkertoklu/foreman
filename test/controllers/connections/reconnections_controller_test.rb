require "test_helper"

class Connections::ReconnectionsControllerTest < ActionDispatch::IntegrationTest
  include OfflineOAuthTestHelper

  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
    @connection = connect_fake_tools(users(:amy_acme))
    @connection.update!(broken_at: 1.hour.ago, failure: "Couldn’t reach the Fake Tools server: invalid token")
  end

  test "the connections page shows the break and the new chat page warns about it" do
    get connections_path
    assert_select "#integrations .settings__count", "0 connected"
    assert_select "#integration_fake_tools .settings__flag--broken", "Broken"
    assert_select "#integration_fake_tools .service__failure", /invalid token/
    assert_select "#integration_fake_tools form[action=?] button[type=submit]", connection_reconnection_path(@connection), "Try again"

    get root_path
    assert_select "#broken_connections .alert__title", /Fake Tools/
  end

  test "trying a token connection again clears the break when the server answers" do
    post connection_reconnection_path(@connection)

    assert_redirected_to connections_path
    assert_equal "Fake Tools is working again.", flash[:notice]
    assert_not @connection.reload.broken?
  end

  test "a token connection still refused stays broken" do
    register_fake_integration :fake_tools, name: "Fake Tools", description: "Test", oauth: false, token: true,
      server: Class.new { def request(*, **) = raise(RubyLLM::MCP::Error, "invalid token") }.new

    post connection_reconnection_path(@connection)

    assert_redirected_to connections_path
    assert_match "add it again with a new token", flash[:alert]
    assert @connection.reload.broken?
  end

  test "an agent using a broken connection says so" do
    agent = users(:amy_acme).agents.create!(name: "Summary", instructions: "Summarize", connection_ids: [ @connection.id ])

    get agent_path(agent)

    assert_select "#broken_connections .alert__title", /Fake Tools/
    assert_select "#broken_connections a[href=?]", connections_path
  end

  test "other people's connections are not found" do
    sign_in_as identities(:mike)

    post connection_reconnection_path(@connection)
    assert_response :not_found
  end

  test "a renewed sign-in that can't start keeps the broken connection" do
    connect_unreachable(:offline, "Offline") do
      connection = users(:amy_acme).connections.create!(integration_key: "offline", status: :connected, broken_at: 1.day.ago, failure: "x")

      post connection_reconnection_path(connection)

      assert_redirected_to connections_path
      assert_equal "Offline couldn’t connect. Try again in a few minutes.", flash[:alert]
      assert connection.reload.broken?
    end
  end
end
