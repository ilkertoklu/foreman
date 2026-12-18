require "test_helper"

class Decision::SnoozeTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @user = users(:dana_globex)
  end

  test "when a snooze runs out, the person's pages hear the new count from the server, without a reload" do
    freeze_time
    count = ->(args) { args.first == "#{@user.to_gid_param}:decisions" }
    Decision::Queue.new(@user).first.snooze(by: @user)

    travel Decision::Snooze::DURATION do
      assert_enqueued_with(job: Turbo::Streams::ActionBroadcastJob, args: count) { perform_enqueued_jobs(only: Decision::Snooze::ReturnJob, at: Time.current) }
      assert_equal 3, Decision::Queue.new(@user).now.size
    end
  end

  test "a snooze pushed back stays quiet when its first hour runs out" do
    freeze_time
    decision = Decision::Queue.new(@user).first
    decision.snooze(by: @user)
    travel(30.minutes) { decision.snooze(by: @user) }

    travel Decision::Snooze::DURATION do
      assert_no_enqueued_jobs(only: Turbo::Streams::ActionBroadcastJob) { perform_enqueued_jobs(only: Decision::Snooze::ReturnJob, at: Time.current) }
      assert_equal 2, Decision::Queue.new(@user).now.size
    end
  end

  test "a snooze is the person's own" do
    Decision::Queue.new(@user).first.snooze(by: users(:zoe_globex))

    assert_not Decision::Queue.new(@user).first.snoozed?
  end
end
