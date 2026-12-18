require "test_helper"

class Chats::GuestSharesControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    @chat = users(:amy_acme).chats.start("Budget", model: ChatModel.default_for(users(:amy_acme)), project: projects(:budget))
    sign_in_as identities(:mike)
  end

  test "a teammate who sees the chat can't show it to guests" do
    post chat_guest_share_path(@chat)

    assert_response :not_found
    assert_not @chat.reload.shown_to_guests?
  end

  test "a teammate who sees the chat can't hide it from guests" do
    @chat.show_to_guests

    delete chat_guest_share_path(@chat)

    assert_response :not_found
    assert @chat.reload.shown_to_guests?
  end
end
