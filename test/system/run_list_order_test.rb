require "application_system_test_case"

class RunListOrderTest < ApplicationSystemTestCase
  setup do
    within_account accounts(:acme)
    @amy = users(:amy_acme)
    @agent = agents(:daily_summary)
    sign_in_as identities(:amy)
  end

  test "a run's updates that arrive before the run itself still leave its newest state" do
    visit_runs_off_the_stream
    run = nil
    broadcasts = capture_run_broadcasts do
      run = @agent.run_later
      respond(run)
    end

    deliver broadcasts.reverse

    within("##{dom_id(run)}") { assert_text "Done" }
    within("#runs") { assert_no_text "Working" }
  end

  test "a list that was read before a run's latest update keeps that update" do
    run = @agent.run_later
    visit_runs_off_the_stream
    older_list = @agent.run_list_stream(@agent.runs.to_a, viewer: @amy, sent_at: SendOrder.now)
    finished = capture_run_broadcasts { respond(run) }

    deliver finished
    within("##{dom_id(run)}") { assert_text "Done" }
    deliver [ older_list ]

    within("##{dom_id(run)}") { assert_text "Done" }
    within("#runs") { assert_no_text "Working" }
  end

  test "runs that start out of order still list newest first" do
    visit_runs_off_the_stream
    runs = []
    broadcasts = capture_run_broadcasts { 2.times { runs << @agent.run_later } }

    deliver broadcasts.reverse

    assert_equal runs.reverse.map { dom_id(it) }, all("#runs > .run-card", count: 2).map { it[:id] }
  end

  private
    def visit_runs_off_the_stream
      visit agent_path(@agent)
      assert_selector "turbo-cable-stream-source[channel=AgentRunsChannel][connected]", visible: :all
      page.execute_script("document.querySelectorAll('turbo-cable-stream-source').forEach(source => source.remove())")
      assert_no_selector "turbo-cable-stream-source", visible: :all
    end

    def capture_run_broadcasts(&)
      capture_turbo_stream_broadcasts([ @agent, :runs, @amy ], &)
    end
end
