require "test_helper"

class ToolCall::DecidableTest < ActiveSupport::TestCase
  test "a change waiting for approval is undecided until someone decides it, and remembers who did" do
    call = ruby_llm_tool_calls(:ticket_request)
    assert_includes RubyLLM::ActiveRecord::ToolCall.undecided, call
    assert call.pending?
    assert call.awaiting_decision?
    assert_not call.decided?

    chats(:ticket_request).decide call, approved: false, by: users(:dana_globex)

    assert_not_includes RubyLLM::ActiveRecord::ToolCall.undecided, call
    assert call.reload.denied?
    assert call.decided?
    assert call.signed_decision?
    assert_equal users(:dana_globex), call.decided_by
  end

  test "a question a server asks waits until it has a response" do
    call = RubyLLM::ActiveRecord::ToolCall.new(name: "fake_tools_create_ticket", mcp_state: { "requests" => [ { "id" => "1" } ] })
    assert call.question_unanswered?
    assert call.server_question_waiting?
    assert call.awaiting_decision?

    call.mcp_state = { "requests" => [ { "id" => "1", "response" => { "action" => "accept" } } ] }
    assert_not call.server_question_waiting?
  end

  test "a question the agent itself asks is never taken for a server's" do
    asked = RubyLLM::ActiveRecord::ToolCall.new(name: Chat::AskPersonTool.tool_name, mcp_state: { "requests" => [ { "id" => "1" } ] })

    assert asked.asked_person?
    assert_not asked.server_question_waiting?
    assert_not asked.signed_decision?
  end
end
