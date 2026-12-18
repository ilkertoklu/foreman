require "test_helper"

class RequestLoggingTest < ActionDispatch::IntegrationTest
  setup do
    @log = StringIO.new
    @logger = ActiveSupport::Logger.new(@log)
    Rails.logger.broadcast_to(@logger)
  end

  teardown { Rails.logger.stop_broadcasting_to(@logger) }

  test "webhook tokens and join codes stay out of the request log" do
    post agent_webhook_path(agents(:github_triage).token), params: "{}", headers: { "Content-Type" => "application/json" }
    get join_path(accounts(:acme).join_code)

    assert_match %r{Started POST "/hooks/\[FILTERED\]"}, @log.string
    assert_match %r{Started GET "/join/\[FILTERED\]"}, @log.string
    assert_no_match agents(:github_triage).token, @log.string
    assert_no_match accounts(:acme).join_code, @log.string
  end

  test "what people write in decisions and drafts, and where their pushes go, stay out of the request log" do
    within_account accounts(:globex)
    sign_in_as identities(:dana)
    dana = users(:dana_globex)
    stub_replies tool_call(:ask_person, question: "When should we ship?", options: [ { label: "Friday", then: "I’ll ship on Friday." }, { label: "Monday", then: "I’ll ship on Monday." } ], recommended: 1), "OK."
    chat = dana.chats.start("Plan the release", model: ChatModel.default_for(dana)).tap { respond(it) }

    post chat_tool_call_answer_path(chat, chat.undecided_tool_calls.sole), params: { text: "Ship it after the audit" }
    post chat_tool_call_denial_path(chats(:ticket_request), ruby_llm_tool_calls(:ticket_request)), params: { reason: "Wrong customer" }
    post agents_draft_path, params: { draft: { description: "Watch the inbox for refunds" } }, as: :turbo_stream
    post profile_push_subscription_path, params: { push_subscription: { endpoint: "https://push.example/device-7", p256dh_key: "key", auth_key: "auth" } }, as: :json

    logged = @log.string.lines.grep(/Parameters:/)
    assert_equal 4, logged.size
    [ "Ship it after the audit", "Wrong customer", "Watch the inbox for refunds", "push.example/device-7" ].each do |written|
      assert_no_match written, logged.join
    end
  end
end
