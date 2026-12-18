require "test_helper"

class Agent::PausableTest < ActiveSupport::TestCase
  test "pausing an agent notes who paused it, and pausing it again keeps that" do
    agent = agents(:daily_summary)

    agent.pause_by(users(:amy_acme))
    agent.pause_by(users(:mike_acme))

    assert agent.paused?
    assert_equal users(:amy_acme), agent.pause.creator
  end

  test "an agent whose creator left can't be resumed until someone else owns it" do
    agent = agents(:daily_summary)
    assert agent.resumable?

    agent.creator.update!(deactivated_at: Time.current)
    assert_not agent.resumable?
  end

  test "resuming a paused agent waits for its next slot instead of catching up" do
    agent = agents(:daily_summary)
    agent.create_pause!

    travel 3.days do
      agent.resume
      assert_not agent.paused?

      assert agent.next_run_at.future?
      assert_no_difference -> { Chat.count } do
        Agent.run_due
      end
    end
  end

  test "an agent that no longer holds together stays paused and says why" do
    agent = agents(:daily_summary)
    agent.update_columns(trigger: "outlook", schedule: nil)
    agent.create_pause!

    assert_not agent.resume
    assert agent.paused?
    assert agent.reload.paused?
    assert_includes agent.errors.full_messages, "Trigger needs Microsoft 365 connected first on the Connections page"
  end
end
