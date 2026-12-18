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

  test "a decision snoozed from two pages at once is snoozed once" do
    decision = Decision::Queue.new(@user).first
    snoozed_from_the_other_page = -> { Decision::Snooze.create!(user: @user, tool_call: decision.tool_call, snoozed_until: Decision::Snooze::DURATION.from_now) }

    racing(snoozed_from_the_other_page) { decision.snooze(by: @user) }

    assert_equal 1, Decision::Snooze.where(user: @user, tool_call: decision.tool_call).count
    assert_not_equal decision, Decision::Queue.new(@user).first
  end

  test "a snooze is the person's own" do
    Decision::Queue.new(@user).first.snooze(by: users(:zoe_globex))

    assert_not Decision::Queue.new(@user).first.snoozed?
  end
end
