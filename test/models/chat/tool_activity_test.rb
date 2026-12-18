require "test_helper"

class Chat::ToolActivityTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @user = users(:amy_acme)
    connect_fake_tools(@user)
    connect_fake_gitlab(@user)
    fake_tools.tool("get_document", "Reads a document.", { url: :string }, title: "Read document", read_only: true) { "Revenue rose 18%." }
  end

  test "each connection gets one line, counting the searches and reads it ran" do
    chat = ask_across_two_connections

    activity = Chat::ToolActivity::Turns.new(chat).working_on(chat.messages.where(role: "assistant").order(:id).first)

    assert_equal [ "Fake Tools", "GitLab" ], activity.lines.map(&:name)
    tools, gitlab = activity.lines
    assert_equal [ 1, 1 ], [ tools.searched, tools.read ]
    assert_equal [ 1, 0 ], [ gitlab.searched, gitlab.read ]
    assert gitlab.nothing_found?
    assert_equal 2, activity.searched_count
    assert_equal 1, activity.read_count
  end

  test "a long chat's steps are summed up without a query for each turn" do
    queries = [ 1, 4 ].map do |turns|
      chat = @user.chats.start("Question 1", model: ChatModel.default_for(@user))
      turns.times do |turn|
        chat.post("Question #{turn + 1}") if turn.positive?
        stub_replies tool_call(:fake_tools_search_documents, query: "sales #{turn}"), "Answer #{turn}."
        respond(chat)
      end
      steps = chat.messages.answers.where(id: chat.tool_calls.select(:message_id)).to_a
      summaries = Chat::ToolActivity::Turns.new(chat)

      count = 0
      counter = ->(*, payload) { count += 1 unless payload[:name] == "SCHEMA" }
      ActiveSupport::Notifications.subscribed(counter, "sql.active_record") { assert steps.all? { summaries.working_on(it) } }
      count
    end

    assert_equal queries.first, queries.last
  end

  test "the lines update while the answer is being written" do
    chat = @user.chats.start("Where is the sales report?", model: ChatModel.default_for(@user))
    stub_replies tool_call(:fake_tools_search_documents, query: "sales"), "The Q3 report is in Drive."

    streams = capture_turbo_stream_broadcasts([ chat, :messages, @user ]) { respond(chat) }

    step = chat.messages.order(:id).find_by(role: "assistant")
    statuses = streams.select { it["target"] == "message_#{step.id}" && it["method"] == "morph" }.map { it.at_css(".tool-activity__status").text }
    assert_equal "searching…", statuses.first
    assert_equal "1 search", statuses.last
  end

  test "changes are not lookups" do
    activity = activity_of(answered_call("fake_tools_create_ticket", "Ticket #1048 opened", changed: true))

    assert_not activity.any?
  end

  test "camelCase tool names, as Jira's, are told apart by their verb too" do
    activity = activity_of(answered_call("fake_tools_searchJiraIssuesUsingJql", "[]"), answered_call("fake_tools_getJiraIssue", "WEB-12"), answered_call("fake_tools_addCommentToJiraIssue", "ok", changed: true))

    line = activity.lines.sole
    assert_equal [ 1, 1 ], [ line.searched, line.read ]
  end

  test "a read-only tool whose name has no lookup verb counts as a read, not as a change" do
    activity = activity_of(answered_call("fake_tools_find_account", "Account 7"), answered_call("fake_tools_account_credits", "500 credits"))

    line = activity.lines.sole
    assert_equal [ 1, 1 ], [ line.searched, line.read ]
    assert_equal "1 search, 1 read", ApplicationController.helpers.tool_activity_status(line)
  end

  test "a change approved before it ran is not a read" do
    call = answered_call("fake_tools_ticket_status", "Closed")
    call.update!(approval: "approved")

    assert_not activity_of(call).any?
  end

  test "a change allowed in the chat ran without asking, yet isn't counted as a read" do
    chat = @user.chats.start("Open ticket", model: ChatModel.default_for(@user), permission_mode: "ask")
    stub_replies tool_call(:fake_tools_create_ticket, title: "Q2", body: "Revenue"), "OK."
    respond(chat)
    stub_replies "Ticket opened."
    perform_enqueued_jobs { chat.decide chat.undecided_tool_calls.sole, approved: true, in_chat: true }
    chat.post "Open one more"
    stub_replies tool_call(:fake_tools_create_ticket, title: "Q3", body: "Revenue"), "Ticket opened."
    respond(chat)

    call = chat.tool_calls.order(:id).last
    assert_nil call.approval
    assert Decision.new(call).changed_without_asking?
    assert_not activity_of(call).any?
  end

  test "a failed search says the tool couldn't be reached" do
    activity = activity_of(answered_call("fake_tools_search_documents", { error: "timed out" }.to_json))

    assert_equal 1, activity.lines.sole.failed
  end

  test "a search came back empty when its list is empty or it says nothing was found" do
    assert Chat::ToolActivity.nothing_found?("[]")
    assert Chat::ToolActivity.nothing_found?({ nodes: [], pageInfo: {} }.to_json)
    assert Chat::ToolActivity.nothing_found?("No results found.")
    assert Chat::ToolActivity.nothing_found?("")
    assert_not Chat::ToolActivity.nothing_found?("3 documents:\n1. A\n2. B\n3. C")
    assert_not Chat::ToolActivity.nothing_found?("- Invoice not found memo\n- Refund")
    assert_not Chat::ToolActivity.nothing_found?({ data: { items: [ { id: 1 } ] } }.to_json)
    assert_not Chat::ToolActivity.nothing_found?("The report is in Drive.")
  end

  test "a tool that runs queries counts the queries it ran, not the rows they returned" do
    rows = { rows: [ { id: 1 }, { id: 2 }, { id: 3 }, { id: 4 } ] }.to_json
    activity = activity_of(answered_call("fake_tools_run_query", rows), answered_call("fake_tools_runSqlQuery", rows))

    line = activity.lines.sole
    assert_equal [ 0, 2 ], [ line.searched, line.queried ]
    assert_equal "2 queries", ApplicationController.helpers.tool_activity_status(line)
  end

  private
    def ask_across_two_connections
      chat = @user.chats.start("Q3 sales and open merge requests", model: ChatModel.default_for(@user))
      stub_replies tool_call(:fake_tools_search_documents, query: "sales"),
        tool_call(:gitlab_list_merge_requests, project_id: "corp/store"),
        tool_call(:fake_tools_get_document, url: "https://drive.corp.example/docs/q3-sales"),
        "Revenue rose 18%, and there are no open merge requests."
      chat.tap { respond(it) }
    end

    def answered_call(name, result, changed: false)
      chat = @user.chats.start("Question", model: ChatModel.default_for(@user))
      message = chat.messages.create!(role: "assistant")
      call = message.ruby_llm_tool_calls.create!(tool_call_id: "call_#{name}", name: name, arguments: {})
      call.update!(result: chat.messages.create!(role: "tool", content: result))
      Chat::UnaskedChange.create!(tool_call: call) if changed
      call
    end

    def activity_of(*tool_calls)
      Chat::ToolActivity.new(tool_calls, connections: @user.available_connections.to_a)
    end
end
