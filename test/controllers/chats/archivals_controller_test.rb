require "test_helper"

class Chats::ArchivalsControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
    @chat = users(:amy_acme).chats.start("Refund policy", model: ChatModel.default_for(users(:amy_acme)))
    @other = users(:amy_acme).chats.start("Sales summary", model: ChatModel.default_for(users(:amy_acme)))
  end

  test "an archived chat leaves the jump panel and the list for the archive, and comes back" do
    post chat_pin_path(@chat)
    post chat_archival_path(@chat)
    assert_match "Archived", flash[:notice]
    assert_not @chat.reload.pinned?

    get chats_path
    assert_select ".jump-panel__item", text: "Refund policy", count: 0
    assert_select ".chats__row", count: 1
    assert_select ".lists a[href=?]", chats_path(list: "archived"), "Archive"

    get chats_path(list: "archived")
    assert_select ".lists a[aria-current=page]", "Archive"
    assert_select ".chats__count", "1 archived chat"
    assert_select ".chats__row", count: 1, text: /Refund policy/
    assert_select ".chats__actions button", "Unarchive"

    get chat_path(@chat)
    assert_select ".chat-head__context", count: 0

    delete chat_archival_path(@chat)
    get chats_path
    assert_select ".chats__row", count: 2
  end
end
