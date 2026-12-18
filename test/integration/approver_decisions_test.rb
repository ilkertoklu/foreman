require "test_helper"

class ApproverDecisionsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    within_account accounts(:globex)
    @creator, @approver = users(:dana_globex, :zoe_globex)
    @agent = agents(:weekly_report)
    @agent.update_approvers [ @creator, @approver ]
    @run, @tool_call = chats(:weekly_report_run), ruby_llm_tool_calls(:weekly_report_run)
    sign_in_as identities(:zoe)
  end

  test "an approver decides from the queue, with no way to loosen the creator's settings" do
    get decisions_path

    assert_select ".decision-row", 1
    assert_select "form[action=?] button", chat_tool_call_approval_path(@run, @tool_call), "Approve A"
    assert_select "button", text: /Allow for this chat/, count: 0
    assert_select "button", text: "Always allow in this connection", count: 0

    post chat_tool_call_approval_path(@run, @tool_call)

    assert_equal "approved", @tool_call.reload.approval
  end

  test "the approver who approves is named on the call and in the run's steps, not its creator" do
    stub_replies "Opened."
    post chat_tool_call_approval_path(@run, @tool_call)
    perform_enqueued_jobs only: Chat::ResponseJob

    assert_equal @approver.id, Decision.new(@tool_call.reload).decided_by_id

    sign_in_as identities(:dana)
    get chat_path(@run)
    assert_select ".approval--signed .approval__outcome", "Zoe King approved · done"
    assert_select ".tool-group", count: 0
    get agent_path(@agent)
    assert_select ".run-stage__step", /Zoe King approved/
  end

  test "the approver who denies is named with their reason" do
    post chat_tool_call_denial_path(@run, @tool_call), params: { reason: "Let’s talk to the team first." }

    assert_equal @approver.id, Decision.new(@tool_call.reload).decided_by_id
    get chat_path(@run)
    assert_select ".tool-group .tool-activity__status", /\AZoe King denied · Let’s talk to the team first\./
  end

  test "an approver asking to allow a tool for the run is refused, and nothing is decided" do
    post chat_tool_call_approval_path(@run, @tool_call), params: { in_chat: "1" }
    assert_response :forbidden

    assert_equal "pending", @tool_call.reload.approval
  end

  test "the creator still allows a tool for the rest of the run, and is named as its approver" do
    sign_in_as identities(:dana)
    stub_replies "Opened."

    post chat_tool_call_approval_path(@run, @tool_call), params: { in_chat: "1" }
    perform_enqueued_jobs only: Chat::ResponseJob

    assert_equal "remembered", @tool_call.reload.approval
    assert_match "Dana Adams approved this action", @tool_call.result.content
    get chat_path(@run)
    assert_select ".approval--signed .approval__outcome", "Dana Adams approved · done"
    get agent_path(@agent)
    assert_select ".run-stage__step", /Dana Adams approved/
  end

  test "an approver opens the run to read it" do
    get chat_path(@run)

    assert_response :success
    assert_select ".chat-main--readonly"
    assert_select ".approval__arguments", /"title": "Bulk product upload error"/
    assert_select ".approval:not(.approval--others) form[action=?] button", chat_tool_call_approval_path(@run, @tool_call), "Approve"
    assert_select ".chat-status__waiting:not(.chat-status__waiting--others)", "Waiting for your approval."
  end

  test "in a run's chat the question waits in amber, with its answers, on the approver who answers it; the run's creator reads it quiet" do
    @agent.update_approvers [ @approver ]
    stub_replies tool_call(:ask_person, question: "Which price should I use?", options: [ { label: "List price" }, { label: "Promotion" } ], recommended: 1), "OK."
    run = @agent.run_later.tap { respond(it) }.reload
    question = run.undecided_tool_calls.find_by!(name: "ask_person")

    sign_in_as identities(:dana)
    get chat_path(run)
    assert_select ".question.approval--others .approval__status", "Waiting for Zoe King to answer"
    assert_select ".question form", count: 0
    assert_select ".chat-status__waiting.chat-status__waiting--others", "Waiting for Zoe King to answer before it can go on."

    sign_in_as identities(:zoe)
    get chat_path(run)
    assert_select ".chat-main--readonly .question:not(.approval--others) .approval__status", "A question for you"
    assert_select "form[action=?] button.question__option", chat_tool_call_answer_path(run, question), count: 2
    assert_select "form##{dom_id(question, :denial)}[action=?]", chat_tool_call_denial_path(run, question)
    assert_select ".chat-status__waiting:not(.chat-status__waiting--others)", "Waiting for your answer."

    post chat_tool_call_answer_path(run, question), params: { choice: "2" }
    assert_redirected_to chat_path(run)
    assert_equal [ { "choice" => "2" }, @approver.id ], [ question.reload.mcp_state.dig("requests", 0, "response", "content"), Decision.new(question).decided_by_id ]
  end

  test "an approver reading a run sees what it looked up, but not what the creator's tools returned" do
    stub_replies tool_call(:fake_tools_search_documents, query: "Q3"), "Revenue rose 18%."
    run = @agent.run_later.tap { respond(it) }

    get chat_path(run)

    assert_response :success
    assert_no_match "Revenue rose 18% over the previous quarter", response.body
    assert_select ".tool-group .tool-activity__status", /only Dana Adams sees the result/
    assert_select ".tool-group .tool-call--withheld"
  end

  test "an approver answers the agent's question from the queue, seeing the sources it read but not the creator's own" do
    stub_replies tool_call(:fake_tools_search_documents, query: "price"),
      tool_call(:ask_person, question: "Which price should I use?", options: [ { label: "List price", then: "At the list price." }, { label: "Promotion", then: "At the promotional price." } ], recommended: 1, reason: "The promotion runs this week."),
      "OK."
    run = @agent.run_later.tap { respond(it) }.reload
    question = run.undecided_tool_calls.find_by!(name: "ask_person")

    get decisions_path(selected: question.id)
    assert_select ".question .approval__request", "Which price should I use?"
    assert_no_match "drive.corp.example", response.body

    post chat_tool_call_answer_path(run, question), params: { choice: "2" }
    assert_equal [ { "choice" => "2" }, @approver.id ], [ question.reload.mcp_state.dig("requests", 0, "response", "content"), Decision.new(question).decided_by_id ]

    sign_in_as identities(:dana)
    get chat_path(run)
    assert_match "drive.corp.example", response.body
  end

  test "someone who isn't one of the agent's approvers can't decide on its run" do
    @agent.update_approvers [ @creator ]

    post chat_tool_call_approval_path(@run, @tool_call)
    assert_redirected_to decisions_url
    assert_equal "pending", @tool_call.reload.approval
    get chat_path(@run)
    assert_redirected_to chats_path
  end
end
