require "test_helper"

class Chat::TimelineTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @user = users(:amy_acme)
    @connection = connect_fake_tools(@user)
    @agent = agents(:daily_summary)
    @agent.update!(connection_ids: [ @connection.id ])
  end

  test "a watched item's run looks up, then asks before its change" do
    run = watched_run_asking_to_open_a_ticket
    timeline = Chat::Timeline.of(run)

    assert_equal %i[ done done current pending ], %i[ trigger working asking finished ].map { timeline.stage(it) }
    assert_equal @connection, timeline.watched_connection
    assert_equal [ "Fake Tools" ], timeline.activity.lines.map(&:name)
    assert_equal 1, timeline.activity.lines.sole.searched
    assert_equal [ Chat::Timeline::Decision.new(label: "Fake Tools · Open ticket", state: :waiting, decider: nil) ], timeline.decisions
  end

  test "once approved, the run ends after the decision" do
    run = watched_run_asking_to_open_a_ticket
    stub_replies "Ticket #1048 opened."
    run.decide run.undecided_tool_calls.sole, approved: true
    perform_enqueued_jobs only: Chat::ResponseJob

    timeline = Chat::Timeline.of(run.reload)

    assert_equal %i[ done done done done ], %i[ trigger working asking finished ].map { timeline.stage(it) }
    assert_equal [ :approved ], timeline.decisions.map(&:state)
    assert timeline.approved?
  end

  test "a run that asked nothing skips the question, and a failed one ends failed" do
    run = @agent.run_later
    stub_replies "No open tickets."
    respond(run)

    assert_equal :skipped, Chat::Timeline.of(run).stage(:asking)

    run.update!(status: :failed, reply_error: "Out of credits")
    assert_equal :failed, Chat::Timeline.of(run).stage(:finished)
  end

  test "a change the run allowed without asking still shows, by label alone" do
    run = @agent.run_later
    run.update!(permission_mode: "edits")
    stub_replies tool_call(:fake_tools_search_documents, query: "invoice"),
      tool_call(:fake_tools_create_ticket, title: "The invoice won’t open", body: "Atlas Grocers"),
      "Ticket #1048 opened."

    streams = run_cards_streamed_to(@user) { respond(run) }
    timeline = Chat::Timeline.of(run.reload)

    assert_equal [ Chat::Timeline::Change.new(name: "Fake Tools", label: "Fake Tools · Open ticket", state: :done) ], timeline.changes
    assert_empty timeline.decisions
    assert_equal :skipped, timeline.stage(:asking)

    assert_includes streams.last.text.squish, "Fake Tools · Open ticket · done without asking"
    streams.each do |stream|
      [ "The invoice won’t open", "Atlas Grocers", "Q3 Sales Report", "#1048" ].each { assert_not_includes stream.to_html, it }
    end
  end

  test "while it works, a run is making its latest call with no result" do
    run = @agent.run_later
    message = run.messages.create!(role: "assistant")
    searched = message.ruby_llm_tool_calls.create!(tool_call_id: "call_search", name: "fake_tools_search_documents", arguments: {})
    searched.update!(result: run.messages.create!(role: "tool", content: "- Invoice"))
    reading = message.ruby_llm_tool_calls.create!(tool_call_id: "call_read", name: "fake_tools_get_document", arguments: {})

    run.update!(status: :responding)
    assert_equal reading, Chat::Timeline.of(run).running_call
    assert_equal :reading, Agent::Face.of_run(run, timeline: Chat::Timeline.of(run), yours: false)

    run.update!(status: :idle)
    assert_nil Chat::Timeline.of(run).running_call
  end

  test "a page of runs adds up each run's own credits" do
    first, second = @agent.run_later, @agent.run_later
    CreditCharge.create!(account: @agent.account, chat: first, amount: 0.25)
    CreditCharge.create!(account: @agent.account, chat: first, amount: 0.5)

    timelines = Chat::Timeline.for([ first, second ])

    assert_equal 0.75, timelines.fetch(first.id).credits
    assert_equal 0, timelines.fetch(second.id).credits
  end

  test "the agent's page hears of a new run and of each of its steps" do
    streams = run_cards_streamed_to(@user) { watched_run_asking_to_open_a_ticket }

    assert_equal [ "runs" ], streams.select { it["action"] == "prepend" }.map { it["target"] }
    replaced = streams.select { it["action"] == "replace" }
    assert replaced.any?
    assert_includes replaced.last.to_html, "Fake Tools · Open ticket"
  end

  test "each who follows the runs hears of them on their own stream, a waiting one in the words meant for them" do
    mike = users(:mike_acme)
    @agent.update_approvers [ mike ]

    streams = [ @user, mike ].index_with { run_cards_streamed_to(it) { watched_run_asking_to_open_a_ticket } }

    assert_equal "Waiting for approval", streams[@user].last.css(".agent-status").text
    assert_empty streams[@user].last.css(".agent-status--awaiting, .run-stage__action")
    assert_equal "Waiting for you", streams[mike].last.css(".agent-status--awaiting").text
    assert_equal "Answer in Decisions", streams[mike].last.css(".run-stage__action").text
    assert_empty streams[mike].last.css(".mark")
    assert_equal 1, streams[mike].last.css(".run-card__header > svg.agent-face--expecting").size
    assert_equal 1, streams[@user].last.css(".run-card__header > svg.agent-face--calm").size
    assert_empty capture_turbo_stream_broadcasts([ @agent, :runs ]) { watched_run_asking_to_open_a_ticket }
  end

  test "a run that went quiet before it answered, or whose answer was cut off, reads as stopped" do
    unanswered = @agent.run_later.tap { it.update_columns status: "idle" }
    stub_replies "No open tickets."
    answered = @agent.run_later.tap { respond(it) }
    cut_off = @agent.run_later.tap { respond(it) }
    cut_off.messages.answers.last.update_columns finish_reason: "cancelled"

    timelines = Chat::Timeline.for([ unanswered, answered, cut_off ])

    assert_equal [ true, false, true ], [ unanswered, answered, cut_off ].map { timelines.fetch(it.id).stopped? }
    assert_equal [ true, false, true ], [ unanswered, answered, cut_off ].map { it.stopped? }
  end

  test "telling the deciders about a waiting run redraws its card once for each follower" do
    run = watched_run_asking_to_open_a_ticket

    streams = capture_turbo_stream_broadcasts([ @agent, :runs, @user ]) { run.broadcast_deciders }

    assert_equal [ [ "replace", dom_id(run) ], [ "replace", dom_id(@agent, :titles) ] ], streams.map { [ it["action"], it["target"] ] }
  end

  private
    def run_cards_streamed_to(follower, &)
      capture_turbo_stream_broadcasts([ @agent, :runs, follower ], &).reject { it["target"] == dom_id(@agent, :titles) }
    end

    def watched_run_asking_to_open_a_ticket
      @agent.update!(trigger: :watch, watch_connection: @connection, watch_tool: "search_documents")
      run = @agent.run_later(trigger: :watch, input: "New support ticket: the invoice won’t open")
      stub_replies tool_call(:fake_tools_search_documents, query: "invoice"),
        tool_call(:fake_tools_create_ticket, title: "The invoice won’t open", body: "Atlas Grocers"),
        "OK."
      run.tap { respond(it) }
    end
end
