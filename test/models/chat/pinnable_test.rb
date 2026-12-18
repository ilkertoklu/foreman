require "test_helper"

class Chat::PinnableTest < ActiveSupport::TestCase
  setup do
    @amy = users(:amy_acme)
    @older = @amy.chats.start("Refund policy", model: ChatModel.default_for(@amy))
    travel 1.minute
    @newer = @amy.chats.start("Sales summary", model: ChatModel.default_for(@amy))
  end

  test "pinning twice keeps one pin, with who pinned it, and unpinning takes it off" do
    2.times { @older.pin_by(@amy) }

    assert @older.pinned?
    assert_equal @amy, @older.pin.creator
    assert_equal [ @older ], @amy.chats.pinned_conversations.to_a

    @older.unpin
    assert_not @older.reload.pinned?
    assert_equal [ @newer, @older ], @amy.chats.unpinned_conversations.to_a
  end

  test "pinned chats come first, the latest pinned on top, then the rest by last update" do
    third = @amy.chats.start("Credit report", model: ChatModel.default_for(@amy))
    @older.pin_by(@amy)
    travel 1.minute
    @newer.pin_by(@amy)

    assert_equal [ @newer, @older, third ], @amy.chats.pinned_first.to_a
  end
end
