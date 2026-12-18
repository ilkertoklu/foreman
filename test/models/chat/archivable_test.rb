require "test_helper"

class Chat::ArchivableTest < ActiveSupport::TestCase
  setup do
    @amy = users(:amy_acme)
    @chat = @amy.chats.start("Refund policy", model: ChatModel.default_for(@amy))
  end

  test "archiving takes the pin off and keeps who archived it, and unarchiving brings the chat back" do
    @chat.pin_by(@amy)
    2.times { @chat.archive_by(@amy) }

    assert @chat.archived?
    assert_not @chat.reload.pinned?
    assert_equal @amy, @chat.archival.creator
    assert_equal [ @chat ], @amy.chats.archived.to_a
    assert_empty @amy.chats.unarchived

    @chat.unarchive
    assert_not @chat.reload.archived?
    assert_equal [ @chat ], @amy.chats.unarchived.to_a
  end
end
