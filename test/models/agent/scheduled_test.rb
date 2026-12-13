require "test_helper"

class Agent::ScheduledTest < ActiveSupport::TestCase
  test "a scheduled agent whose last run is still answering skips this slot" do
    agent = agents(:daily_summary)
    agent.run_later

    assert_no_difference -> { agent.runs.count } do
      Agent.run_due
    end
    assert agent.reload.next_run_at.future?

    agent.runs.first.update!(status: :idle)
    agent.update_column :next_run_at, 1.minute.ago
    assert_difference -> { agent.runs.count }, 1 do
      Agent.run_due
    end
  end

  test "every fifteen minutes, a slot that comes while the last run still answers is skipped" do
    travel_to Time.zone.local(2026, 11, 18, 12, 5)
    agent = agents(:daily_summary)
    agent.update!(frequency: "minutes", interval_minutes: 15)
    agent.update_column :next_run_at, 1.minute.ago
    agent.run_later

    assert_no_difference -> { agent.runs.count } do
      Agent.run_due
    end
    assert_equal Time.zone.local(2026, 11, 18, 12, 15), agent.reload.next_run_at
  end

  test "a run waiting for approval doesn't hold the schedule" do
    agent = agents(:daily_summary)
    agent.run_later.update!(status: :waiting_for_approval)

    assert_difference -> { agent.runs.count }, 1 do
      Agent.run_due
    end
  end
end
