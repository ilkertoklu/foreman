require "application_system_test_case"

class QueuedMessagesTest < ApplicationSystemTestCase
  setup do
    within_account accounts(:acme)
    @amy = users(:amy_acme)
    @chat = @amy.chats.start("Summarize the quotes", model: ChatModel.default_for(@amy))
    sign_in_as identities(:amy)
  end

  test "a message sent while the answer is written waits as Queued, can be withdrawn, and joins the answer" do
    visit chat_path(@chat)

    stub_replies "3 quotes are open.", "The biggest is Atlas Grocers’."
    while_answering do
      send_message "Which one is the biggest?"
      assert_selector ".message--queued", text: "Which one is the biggest?"
      send_message "Never mind"

      within(".message--queued", text: "Never mind") do
        assert_selector ".message__queued-label", text: "Queued"
        click_on "Undo"
      end
      assert_no_selector ".message--queued", text: "Never mind"
      assert_selector ".message--queued", count: 1
    end
    respond(@chat)

    assert_text "The biggest is Atlas Grocers’."
    assert_no_selector ".message--queued"
    assert_selector ".message--user .message__text", text: "Which one is the biggest?"
    assert_no_text "Never mind"
    assert_equal [ "Summarize the quotes", "Which one is the biggest?" ], @chat.messages.questions.order(:id).pluck(:content)
  end

  private
    def send_message(text)
      fill_in "Message", with: text
      click_on "Send"
      assert_field "Message", with: ""
    end
end
