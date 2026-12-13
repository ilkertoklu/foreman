require "test_helper"

class Chats::PinsControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
    @chat = users(:amy_acme).chats.start("Refund policy", model: ChatModel.default_for(users(:amy_acme)))
    @other = users(:amy_acme).chats.start("Sales summary", model: ChatModel.default_for(users(:amy_acme)))
  end

  test "a pinned chat heads the jump panel" do
    post chat_pin_path(@chat)
    assert_equal "Pinned the chat.", flash[:notice]

    get chats_path
    assert_select "nav[aria-labelledby=jump_panel_pinned] .jump-panel__item", "Refund policy"
    assert_select "nav[aria-labelledby=jump_panel_recent] .jump-panel__item", count: 1, text: "Sales summary"

    delete chat_pin_path(@chat)
    get chats_path
    assert_select "nav[aria-labelledby=jump_panel_pinned]", count: 0
  end
end
