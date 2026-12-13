require "test_helper"

class Agent::PollingTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @user = users(:amy_acme)
    @connection = connect_fake_tools(@user)
    @tickets = [ "- #1042 Invoice PDF won't open — 2 days ago", "- #1045 Password email never arrives — 5 hours ago" ]
    fake_tools.tool("list_tickets", "Open tickets", { status: :string }, read_only: true) { "Open tickets:\n#{@tickets.join("\n")}\n" }
  end

  test "a watch needs one of the creator's connections and a tool that only reads" do
    agent = @user.agents.new(name: "Tickets", instructions: "Reply", trigger: :watch)
    assert_not agent.valid?
    assert agent.errors[:watch_connection_id].any?
    assert agent.errors[:watch_tool].any?

    agent.assign_attributes(watch_connection_id: @connection.id.to_s, watch_tool: "create_ticket")
    assert_not agent.valid?
    assert_includes agent.errors[:watch_tool], "must be a tool that only reads"

    agent.watch_tool = "list_tickets"
    agent.watch_arguments_json = "[1, 2]"
    assert_not agent.valid?
    assert agent.errors[:watch_arguments].any?

    agent.watch_arguments_json = %({ "status": "open" })
    assert agent.valid?
    assert_equal({ "status" => "open" }, agent.watch_arguments)
  end

  test "the first call only marks what's there; each new item then starts one run, once" do
    agent = create_agent

    assert_no_difference -> { agent.runs.count } do
      agent.poll
    end
    assert_equal({ name: "list_tickets", arguments: { "status" => "open" } }, fake_tools.calls.last)

    @tickets.unshift "- #1047 Bulk product upload error — 1 minute ago"
    @tickets[1] = "- #1042 Invoice PDF won't open — 3 days ago"
    assert_difference -> { agent.runs.count }, 1 do
      agent.poll
    end

    run = agent.runs.first
    assert run.triggered_by_watch?
    assert run.outside_input?
    assert_match "#1047 Bulk product upload error", run.messages.sole.content
    assert_match "<data>", run.messages.sole.content

    run.update!(status: :idle)
    assert_no_difference -> { agent.runs.count } do
      agent.reload.poll
    end
  end

  test "JSON answers are told apart by their ids" do
    fake_tools.tool("list_issues", "Issues", {}, read_only: true) { { issues: @issues }.to_json }
    @issues = [ { id: "A-1", title: "Sign-in error", updatedAt: "yesterday" } ]
    agent = create_agent(tool: "list_issues", arguments: "")
    agent.poll

    @issues = [ { id: "A-1", title: "Sign-in error", updatedAt: "today" }, { id: "A-2", title: "Slow report" } ]
    assert_difference -> { agent.runs.count }, 1 do
      agent.poll
    end
    assert_match "Slow report", agent.runs.first.messages.sole.content
  end

  test "a broken connection stops the watch and says why on the agent, and is looked at again on the next check, not retried" do
    agent = create_agent
    agent.update_column :next_run_at, 1.second.ago
    @connection.update!(broken_at: Time.current)

    assert_no_difference -> { agent.runs.count } do
      freeze_time do
        Agent.poll_watched
        perform_enqueued_jobs
        assert_no_enqueued_jobs
        assert_equal 1.minute.from_now, agent.reload.next_run_at
      end
    end
    assert_match "is disconnected", agent.watch_error
    assert_equal 0, fake_tools.calls.size

    @connection.update!(broken_at: nil)
    agent.poll
    assert_nil agent.reload.watch_error
  end

  test "a new tool or input starts over, so what it already lists doesn't count as new" do
    agent = create_agent
    agent.poll
    assert agent.reload.watched_keys.present?

    agent.update!(watch_arguments_json: %({ "status": "closed" }))
    assert_nil agent.watched_keys
  end

  test "polled again a minute after the last check ended" do
    agent = create_agent
    agent.update_column :next_run_at, 1.minute.ago

    freeze_time do
      perform_enqueued_jobs { Agent.poll_watched }
      assert_equal 1.minute.from_now, agent.reload.next_run_at
    end
  end

  test "a failing check is tried again less often each time and says so once; once it works it is checked every minute and starts over" do
    agent = create_agent
    agent.poll
    agent.update_column :next_run_at, 1.second.ago

    waits = []
    fake_tools.define_singleton_method(:request) { |*, **| raise Faraday::ConnectionFailed, "couldn’t connect" }
    reports = capture_error_reports(Faraday::ConnectionFailed) do
      freeze_time do
        Agent.poll_watched
        4.times do
          perform_enqueued_jobs
          retry_at = enqueued_jobs.sole[:at]
          waits << (retry_at - Time.current.to_f).round
          assert_operator agent.reload.next_run_at, :>, Time.zone.at(retry_at)
          assert_empty Agent.due_to_poll
        end
      end
    end

    assert_equal waits.sort, waits.uniq
    assert_operator waits.last, :>, 1.minute
    assert_equal 1, reports.size
    assert_equal "couldn’t connect", agent.watch_error

    fake_tools.singleton_class.remove_method(:request)
    freeze_time do
      perform_enqueued_jobs
      assert_no_enqueued_jobs
      assert_nil agent.reload.watch_error
      assert_equal 1.minute.from_now, agent.next_run_at
    end

    fake_tools.define_singleton_method(:request) { |*, **| raise Faraday::ConnectionFailed, "couldn’t connect" }
    travel 1.minute
    freeze_time do
      Agent.poll_watched
      perform_enqueued_jobs
      assert_equal waits.first, (enqueued_jobs.sole[:at] - Time.current.to_f).round
    end
  end

  test "a check that outlasts the minute isn't started again by the next one, so a new item starts one run" do
    agent = create_agent
    agent.poll
    @tickets.unshift "- #1047 Bulk product upload error — 1 minute ago"
    next_minute = false
    fake_tools.tool("list_tickets", "Open tickets", { status: :string }, read_only: true) do
      unless next_minute
        next_minute = true
        travel 90.seconds
        Agent.poll_watched
      end
      "Open tickets:\n#{@tickets.join("\n")}\n"
    end
    agent.update_column :next_run_at, 1.second.ago

    assert_difference -> { agent.runs.count }, 1 do
      perform_enqueued_jobs { Agent.poll_watched }
    end
  end

  private
    def create_agent(tool: "list_tickets", arguments: %({ "status": "open" }))
      @user.agents.create!(name: "Tickets", instructions: "Reply", trigger: :watch,
        watch_connection_id: @connection.id.to_s, watch_tool: tool, watch_arguments_json: arguments)
    end
end
