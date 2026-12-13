require "test_helper"

class Connection::HealthTest < ActiveSupport::TestCase
  setup do
    @user = users(:amy_acme)
    @connection = connect_fake_tools(@user)
  end

  test "a working connection passes its check and stays available" do
    assert @connection.check_health
    assert_not @connection.broken?
    assert_includes @user.available_connections, @connection
  end

  test "a connection that fails its check is marked broken and left out of chats and runs" do
    agent = @user.agents.create!(name: "Summary", instructions: "Summarize", connection_ids: [ @connection.id ])
    break_fake_tools

    assert_not @connection.check_health

    assert @connection.reload.broken?
    assert_equal "Couldn’t reach the Fake Tools server: invalid token", @connection.failure
    assert_empty @user.available_connections
    assert_empty agent.usable_connections
    assert_equal [ @connection ], agent.broken_connections.to_a

    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user))
    respond(chat)
    assert chat.reload.idle?
    assert_empty connection_tools(chat)
  end

  test "a check that passes again clears the break" do
    @connection.update!(broken_at: 1.day.ago, failure: "x")

    assert @connection.check_health
    assert_not @connection.reload.broken?
    assert_nil @connection.failure
  end

  test "signing in again clears the break" do
    @connection.update!(broken_at: 1.day.ago, failure: "x")
    accept_every_sign_in

    @connection.authorize({})

    assert_not @connection.reload.broken?
  end

  private
    def break_fake_tools
      register_fake_integration :fake_tools, name: "Fake Tools", description: "Test", oauth: false, token: true,
        server: Class.new { def request(*, **) = raise(RubyLLM::MCP::Error, "invalid token") }.new
    end
end
