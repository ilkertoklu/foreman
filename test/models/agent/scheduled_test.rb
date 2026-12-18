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

  test "schedules compile to cron in the app's time zone" do
    monday = Time.zone.local(2026, 10, 26, 8, 0)
    travel_to monday do
      agent = users(:amy_acme).agents.create!(name: "Report", instructions: "Summarize", trigger: :schedule, frequency: "weekdays", time_of_day: "09:30")

      assert_equal "30 9 * * 1-5", agent.schedule
      assert_equal Time.zone.local(2026, 10, 26, 9, 30), agent.next_run_at
      assert_equal "Every weekday at 09:30", agent.schedule_summary
    end
  end

  test "weekly schedules keep their form fields" do
    agent = users(:amy_acme).agents.create!(name: "Report", instructions: "Summarize", trigger: :schedule, frequency: "weekly", day_of_week: 1, time_of_day: "08:00")
    agent = Agent.find(agent.id)

    assert_equal [ "weekly", 1, "08:00" ], [ agent.frequency, agent.day_of_week, agent.time_of_day ]
    assert_equal "Every Monday at 08:00", agent.schedule_summary
  end

  test "several times a day run at each, the soonest first" do
    travel_to Time.zone.local(2026, 10, 26, 10, 0)
    agent = users(:amy_acme).agents.create!(name: "Report", instructions: "Summarize", trigger: :schedule, frequency: "daily", time_of_day: "14:30, 9.00 18:00")

    assert_equal "09:00, 14:30, 18:00", agent.time_of_day
    assert_equal "0 9,18 * * *; 30 14 * * *", agent.schedule
    assert_equal Time.zone.local(2026, 10, 26, 14, 30), agent.next_run_at
    assert_equal "Every day at 09:00, 14:30, and 18:00", agent.schedule_summary

    travel_to Time.zone.local(2026, 10, 26, 14, 30, 5)
    assert agent.claim_scheduled_run
    assert_equal Time.zone.local(2026, 10, 26, 18, 0), agent.reload.next_run_at
  end

  test "a monthly schedule runs on its day of the month" do
    travel_to Time.zone.local(2026, 10, 26, 10, 0) do
      agent = users(:amy_acme).agents.create!(name: "Month end", instructions: "Summarize", trigger: :schedule, frequency: "monthly", day_of_month: 5, time_of_day: "08:00")

      assert_equal "0 8 5 * *", agent.schedule
      assert_equal Time.zone.local(2026, 11, 5, 8, 0), agent.next_run_at
      assert_equal "On day 5 of every month at 08:00", agent.schedule_summary
    end
  end

  test "a schedule every few minutes runs on the quarter, third or half hour" do
    travel_to Time.zone.local(2026, 10, 26, 10, 7) do
      agent = users(:amy_acme).agents.create!(name: "Queue", instructions: "Look", trigger: :schedule, frequency: "minutes", interval_minutes: 15, time_of_day: "")

      assert_equal "*/15 * * * *", agent.schedule
      assert_equal Time.zone.local(2026, 10, 26, 10, 15), agent.next_run_at
      assert_equal "Every 15 minutes", agent.schedule_summary
    end
  end

  test "times, days of the month and intervals outside the choices are refused" do
    agent = users(:amy_acme).agents.new(name: "Report", instructions: "Summarize", trigger: :schedule, frequency: "daily")

    agent.time_of_day = "9, 14:00"
    assert_not agent.valid?
    assert agent.errors[:time_of_day].any?

    agent.time_of_day = (8..15).map { format("%02d:00", it) }.join(", ")
    assert_not agent.valid?

    agent.assign_attributes frequency: "monthly", time_of_day: "08:00", day_of_month: 31
    assert_not agent.valid?
    assert agent.errors[:day_of_month].any?

    agent.assign_attributes frequency: "minutes", interval_minutes: 5
    assert_not agent.valid?
    assert agent.errors[:interval_minutes].any?
  end

  test "a frequency outside the choices is refused whatever starts the agent" do
    agent = users(:amy_acme).agents.new(name: "Report", instructions: "Summarize", trigger: :manual, frequency: "yearly")

    assert_not agent.valid?
    assert agent.errors[:frequency].any?
  end

  test "other triggers have no schedule" do
    agent = agents(:daily_summary)
    agent.update!(trigger: :manual)

    assert_nil agent.schedule
    assert_nil agent.next_run_at
  end

  test "a scheduled agent that is due runs once, and its next run is set" do
    assert_difference -> { agents(:daily_summary).runs.count }, 1 do
      2.times { Agent.run_due }
    end

    run = agents(:daily_summary).runs.first
    assert_equal "schedule", run.trigger
    assert agents(:daily_summary).reload.next_run_at.future?
  end

  test "saving an agent whose run is due doesn't skip that run" do
    agent = agents(:daily_summary)
    agent.update_column :next_run_at, 1.second.ago

    agent.update!(name: "Morning summary")

    assert_difference -> { agent.runs.count }, 1 do
      Agent.run_due
    end
  end

  test "paused agents don't run on schedule" do
    agents(:daily_summary).create_pause!

    assert_no_difference -> { Chat.count } do
      Agent.run_due
    end
  end
end
