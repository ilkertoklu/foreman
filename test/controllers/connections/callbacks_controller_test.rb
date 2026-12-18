require "test_helper"

class Connections::CallbacksControllerTest < ActionDispatch::IntegrationTest
  include OfflineOAuthTestHelper

  setup do
    connect_offline :offline, "Offline"
    within_account accounts(:acme)
    sign_in_as identities(:amy)
  end

  test "connecting sends the person to the provider and the callback completes it" do
    post connections_path(integration: "offline")
    assert_redirected_to "https://auth.example.com/authorize?redirect_uri=#{CGI.escape(connections_callback_url(script_name: ""))}"

    get connections_callback_url(script_name: "", code: "good", state: "s")

    assert_redirected_to connections_url(script_name: accounts(:acme).slug)
    assert users(:amy_acme).connections.sole.connected?
  end

  test "connecting from a chat comes back to that chat, and an address on another site is ignored" do
    post connections_path(integration: "offline", return_to: new_chat_path)
    get connections_callback_url(script_name: "", code: "good")

    assert_redirected_to new_chat_path
    assert_equal "Offline is connected.", flash[:notice]

    users(:amy_acme).connections.destroy_all
    post connections_path(integration: "offline", return_to: "https://evil.example.com/")
    get connections_callback_url(script_name: "", code: "good")

    assert_redirected_to connections_url(script_name: accounts(:acme).slug)
  end

  test "connecting from the connect button in an answer comes back to that chat, and the answer is set to carry on" do
    chat = users(:amy_acme).chats.start("What’s in my mail today?", model: ChatModel.default_for(users(:amy_acme)))
    stub_replies tool_call(:connect_service, service: "offline"), "Three emails came in today."
    respond(chat)
    tool_call = chat.undecided_tool_calls.sole

    get chat_path(chat)
    assert_select "##{ActionView::RecordIdentifier.dom_id(tool_call)}.connect-request" do
      assert_select ".approval__request", /Offline/
      assert_select "form[action=?] input[name=return_to][value=?]", connections_path(integration: "offline"), chat_path(chat, anchor: ActionView::RecordIdentifier.dom_id(tool_call))
    end
    assert_select ".chat-status__waiting"

    post connections_path(integration: "offline", return_to: chat_path(chat))
    assert_enqueued_with job: Chat::ResponseJob, args: [ chat ] do
      perform_enqueued_jobs(only: Connection::ContinueChatsJob) { get connections_callback_url(script_name: "", code: "good") }
    end

    assert_redirected_to chat_path(chat)
    assert_empty chat.reload.pending_questions
    assert_equal users(:amy_acme).id, Decision.new(tool_call.reload).decided_by_id
  end

  test "a denied authorization removes the pending connection" do
    post connections_path(integration: "offline")

    get connections_callback_url(script_name: "", error: "access_denied")

    assert_redirected_to connections_url(script_name: accounts(:acme).slug)
    assert_equal "Connecting Offline was canceled.", flash[:alert]
    assert_empty users(:amy_acme).connections
  end

  test "a failed authorization leaves the connection unconnected, for the abandoned cleanup" do
    post connections_path(integration: "offline")

    get connections_callback_url(script_name: "", code: "bad")

    assert_equal "Offline couldn’t connect. Try connecting again.", flash[:alert]
    assert users(:amy_acme).connections.sole.pending?
  end

  test "a second callback failing after the first connected keeps the connection" do
    post connections_path(integration: "offline")

    get connections_callback_url(script_name: "", code: "used")

    assert users(:amy_acme).connections.sole.connected?
    assert_equal "Offline is connected.", flash[:notice]
  end

  test "a callback without a pending connection goes to the account menu" do
    get connections_callback_url(script_name: "", code: "good")
    assert_redirected_to session_menu_url(script_name: "")
  end

  test "a broken connection is signed in again and comes back working" do
    connection = users(:amy_acme).connections.create!(integration_key: "offline", status: :connected, broken_at: 1.day.ago, failure: "x")

    post connection_reconnection_path(connection)
    assert_redirected_to "https://auth.example.com/authorize?redirect_uri=#{CGI.escape(connections_callback_url(script_name: ""))}"

    get connections_callback_url(script_name: "", code: "good", state: "s")

    assert_redirected_to connections_url(script_name: accounts(:acme).slug)
    connection.reload
    assert_not connection.broken?
  end

  test "cancelling a renewed sign-in keeps the broken connection" do
    connection = users(:amy_acme).connections.create!(integration_key: "offline", status: :connected, broken_at: 1.day.ago, failure: "x")
    post connection_reconnection_path(connection)

    get connections_callback_url(script_name: "", error: "access_denied")

    assert connection.reload.broken?
  end
end
