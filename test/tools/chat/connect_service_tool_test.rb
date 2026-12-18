require "test_helper"

class Chat::ConnectServiceToolTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    register_fake_integration :fake_mail, name: "Fake Mail", description: "Test", oauth: false, token: true, server: fake_tools
    @user = users(:amy_acme)
    stub_replies tool_call(:connect_service, service: "fake_mail"), "You have three emails in your inbox."
    @chat = @user.chats.start("What’s in my inbox today?", model: ChatModel.default_for(@user))
  end

  test "a chat without the service is offered a connect button and told which services are not connected" do
    stub_replies "Hello."
    respond(@chat)

    tool = request_body(@chat)["tools"].find { it["name"] == "connect_service" }
    assert_match "Not connected yet:", tool["description"]
    assert_match "fake_mail (Fake Mail)", tool["description"]
    assert_includes tool.dig("parameters", "properties", "service", "enum"), "fake_mail"
  end

  test "the answer stops on the connect button, waits as a question, and carries on by itself once the service is connected" do
    respond(@chat)

    assert @chat.reload.waiting_for_approval?
    tool_call = @chat.undecided_tool_calls.sole
    question = Chat::ServerQuestion.new(tool_call)
    assert question.url?
    assert_equal "Fake Mail needs to be connected", question.text
    assert_match %r{/connections\?service=fake_mail#integration_fake_mail\z}, question.url
    assert_equal [ :question, "Fake Mail needs to be connected" ], Decision.new(tool_call).then { [ it.kind, it.summary ] }

    connection = @user.connections.create!(integration_key: "fake_mail", access_token: "secret")
    perform_enqueued_jobs { assert connection.verify }

    assert @chat.reload.idle?
    assert_equal "You have three emails in your inbox.", @chat.messages.last.content
    assert_match "Fake Mail is connected; its tools start with fake_mail_", sent_tool_results(@chat).sole
    assert_includes offered_tools(@chat), "fake_mail_search_documents"
    assert_equal @user.id, Decision.new(tool_call.reload).decided_by_id
  end

  test "fixing a broken connection to the service carries the answer on" do
    connection = @user.connections.create!(integration_key: "fake_mail", access_token: "secret", status: :connected, broken_at: 1.hour.ago, failure: "x")
    respond(@chat)
    assert @chat.reload.waiting_for_approval?

    assert_performed_with(job: Connection::ContinueChatsJob, args: [ connection ]) { assert connection.check_health }

    assert @chat.reload.idle?
    assert_match "Fake Mail is connected", sent_tool_results(@chat).sole
  end

  test "a chat that settles into waiting picks up a service connected while it was still working" do
    respond(@chat)
    @user.connections.create!(integration_key: "fake_mail", access_token: "secret").update_columns(status: "connected")

    assert_enqueued_with(job: Chat::ResponseJob) { respond(@chat) }
    assert_empty @chat.reload.pending_questions
  end

  test "another service connecting leaves the question waiting" do
    respond(@chat)

    perform_enqueued_jobs { connect_fake_tools(@user).tap { it.update!(status: :pending) }.connected! }

    assert @chat.reload.waiting_for_approval?
  end

  test "saying not now lets the answer go on without the service" do
    respond(@chat)
    tool_call = @chat.undecided_tool_calls.sole

    perform_enqueued_jobs { assert @chat.decide(tool_call, approved: false, question_id: Chat::ServerQuestion.new(tool_call).question.id) }

    assert @chat.reload.idle?
    assert_match "the person didn’t want to connect it for now", sent_tool_results(@chat).sole
  end

  test "a service connected in the meantime is used without asking" do
    @user.connections.create!(integration_key: "fake_mail", access_token: "secret", status: :connected)
    respond(@chat)

    assert @chat.reload.idle?
    assert_match "Fake Mail is connected", sent_tool_results(@chat).sole
  end
end
