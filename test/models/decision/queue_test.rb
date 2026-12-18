require "test_helper"

class Decision::QueueTest < ActiveSupport::TestCase
  setup do
    @user = users(:dana_globex)
  end

  test "a snoozed decision waits at the end of the queue for an hour, then takes its place again" do
    first, second, third = chats(:ticket_request, :support_tickets_run, :weekly_report_run)
    Decision::Queue.new(@user).first.snooze(by: @user)

    queue = Decision::Queue.new(@user)
    assert_equal [ second, third, first ], queue.map(&:chat)
    assert queue.to_a.last.snoozed?
    assert_equal [ second, third ], queue.now.map(&:chat), "only what isn't snoozed waits now"
    assert_equal 2, @user.decisions_waiting_count, "the count the bar shows, counted without loading the queue"

    travel Decision::Snooze::DURATION + 1.minute do
      assert_equal [ first, second, third ], Decision::Queue.new(@user).map(&:chat)
      assert_equal 3, @user.decisions_waiting_count
    end
  end

  test "once the picked decision is decided, the queue moves on to the one after it" do
    first, second, third = chats(:ticket_request, :support_tickets_run, :weekly_report_run)
    decided = second.undecided_tool_calls.sole

    second.decide decided, approved: false
    queue = Decision::Queue.new(@user)

    assert_equal third, queue.pick(decided.id).chat
    assert_equal first, queue.pick(nil).chat
    assert_equal first, queue.pick(third.undecided_tool_calls.sole.id + 1000).chat
  end

  test "a named decision is picked from whichever list it is in, and a skip stays in that list" do
    first, second, third = chats(:ticket_request, :support_tickets_run, :weekly_report_run)
    Decision::Queue.new(@user).first.snooze(by: @user)
    queue = Decision::Queue.new(@user)
    put_off = first.undecided_tool_calls.sole

    assert_equal first, queue.pick(put_off.id).chat
    assert_equal "snoozed", queue.view_of(queue.pick(put_off.id))
    assert_equal third, queue.pick(third.undecided_tool_calls.sole.id, view: "snoozed").chat
    assert_equal "now", queue.view_of(queue.pick(third.undecided_tool_calls.sole.id, view: "snoozed"))
    assert_equal second, queue.pick(nil).chat
    assert_equal first, queue.pick(nil, view: "snoozed").chat
    assert_equal second, queue.after(queue.pick(third.undecided_tool_calls.sole.id)).chat
    assert_nil queue.after(queue.pick(put_off.id))
  end
end
