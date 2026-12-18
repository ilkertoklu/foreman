require "test_helper"

class Integration::GmailTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  DRAFT = { id: "r-1", message: { payload: { headers: [
    { name: "To", value: "Alex Carter <alex@atlas.example>" }, { name: "Cc", value: "billing@acme.example" }, { name: "Subject", value: "October invoice" }
  ] } } }

  setup do
    register_fake_integration :gmail_fake, type: Integration::Gmail, name: "Gmail", description: "Test", oauth: false, token: true, server: fake_tools

    @user = users(:amy_acme)
    @connection = @user.connections.create!(integration_key: "gmail_fake", access_token: "google-token", status: :connected)
    @chat = @user.chats.start("Send the October invoice draft", model: ChatModel.default_for(@user))
    @sent = []
    @stubs.get("/gmail/v1/users/me/drafts/r-1") do |env|
      assert_equal "Bearer google-token", env.request_headers["Authorization"]
      [ 200, { "Content-Type" => "application/json" }, DRAFT.to_json ]
    end
    @stubs.post("/gmail/v1/users/me/drafts/send") { |env| @sent << JSON.parse(env.body); [ 200, {}, { id: "m-9" }.to_json ] }
  end

  test "sending asks every time, even when the chat edits without asking and allows this tool" do
    @chat.update!(permission_mode: "edits", allowed_tool_names: %w[ gmail_fake_send_draft ])
    ask_to_send to: "alex@atlas.example, billing@acme.example"

    assert @chat.reload.waiting_for_approval?
    assert_empty @sent
    tool_call = @chat.undecided_tool_calls.sole
    assert_equal "Gmail · Send draft", @chat.tool_label(tool_call.name)

    page = ApplicationController.render(partial: "messages/approval", locals: { decision: Decision.new(tool_call, chat: @chat) })
    assert_no_match(/allow/i, page)

    stub_replies "Sent."
    perform_enqueued_jobs { @chat.decide tool_call, approved: true }

    assert_equal [ { "id" => "r-1" } ], @sent
    assert_match(/\AEmail sent\.\n\n#{@user.name} /, @chat.messages.where(role: "tool").sole.content)
  end

  test "a draft whose recipients or subject differ from what was approved stays unsent" do
    ask_to_send to: "alex@atlas.example"
    perform_enqueued_jobs { @chat.decide @chat.undecided_tool_calls.sole, approved: true }

    assert_empty @sent
    assert_match "don't match", @chat.messages.where(role: "tool").sole.content
  end

  test "a connection made before sending was allowed is told to reconnect" do
    stub_upstream_calls
    @stubs.get("/gmail/v1/users/me/drafts/r-1") { [ 403, {}, "insufficient scope" ] }
    ask_to_send to: "alex@atlas.example, billing@acme.example"
    perform_enqueued_jobs { @chat.decide @chat.undecided_tool_calls.sole, approved: true }

    assert_match(/reconnect/i, @chat.messages.where(role: "tool").sole.content)
  end

  test "a rehearsal only describes the mail" do
    run = @user.agents.create!(name: "Invoices", instructions: "Send", connection_ids: [ @connection.id ]).run_later(rehearsal: true)
    stub_replies tool_call(:gmail_fake_send_draft, draft_id: "r-1", to: "alex@atlas.example", subject: "October invoice"), "OK."
    respond(run)

    assert run.reload.idle?
    assert_empty @sent
    assert_match(/\AREHEARSAL: /, run.messages.where(role: "tool").sole.content)
  end

  test "Gmail asks for permission to send" do
    assert_includes Integration.find(:gmail).oauth[:scopes], "https://www.googleapis.com/auth/gmail.send"
  end

  private
    def ask_to_send(to:)
      stub_replies tool_call(:gmail_fake_send_draft, draft_id: "r-1", to: to, subject: "October invoice"), "OK."
      respond(@chat)
    end
end
