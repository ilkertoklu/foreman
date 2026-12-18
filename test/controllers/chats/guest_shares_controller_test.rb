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

  test "a chat outside a project or an agent run stays hidden from guests and says why" do
    sign_in_as identities(:amy)
    outside = users(:amy_acme).chats.start("Notes", model: ChatModel.default_for(users(:amy_acme)))
    run = agents(:daily_summary).tap { it.update!(project: projects(:budget)) }.run_later(input: "Go")

    [ outside, run ].each do |chat|
      post chat_guest_share_path(chat)

      assert_redirected_to chat_path(chat)
      assert_equal "Only project chats can be shown to guests.", flash[:alert]
      assert_not chat.reload.shown_to_guests?
    end
  end

  test "a chat in the project everyone is in stays hidden from guests and says why" do
    sign_in_as identities(:amy)
    chat = users(:amy_acme).chats.start("Notes", model: ChatModel.default_for(users(:amy_acme)), project: projects(:acme_hq))

    post chat_guest_share_path(chat)

    assert_equal "The project everyone is in can’t be shown to guests, because it can’t have guests.", flash[:alert]
    assert_not chat.reload.shown_to_guests?
  end
end
