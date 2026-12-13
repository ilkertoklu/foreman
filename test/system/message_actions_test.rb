require "application_system_test_case"

class MessageActionsTest < ApplicationSystemTestCase
  setup do
    within_account accounts(:acme)
    @amy = users(:amy_acme)
    sign_in_as identities(:amy)
    @chat = @amy.chats.start("How long is the refund window?", model: ChatModel.default_for(@amy))
    stub_replies "14 days."
    respond(@chat)
    @chat.post "What about damaged products?"
    stub_replies "30 days."
    respond(@chat)
  end

  test "without a pointer the latest answer shows its actions, and the others show theirs once touched" do
    page.current_window.resize_to 390, 844
    visit chat_path(@chat)

    first_answer, last_answer = all(".message--assistant", count: 2).to_a
    within(last_answer) { assert_button "Answer again" }
    within(first_answer) { assert_no_button "Answer again" }

    first_answer.click
    within(first_answer) { assert_button "Answer again" }

    question = find(".message--user", text: "What about damaged products?")
    within(question) { assert_no_button "Ask again" }
    question.click
    within(question) do
      assert_button "Copy"
      assert_button "Ask again"
    end
  end

  test "a question is asked again once the person confirms it" do
    visit chat_path(@chat)

    question = find(".message--user", text: "How long is the refund window?")
    question.click
    within(question) { click_on "Ask again" }
    within("#confirm") do
      assert_text "Ask this question again?"
      click_on "Ask again"
    end

    assert_no_text "What about damaged products?"
    assert_selector ".chat-status--responding"
  end

  test "copying an answer says it was copied" do
    visit chat_path(@chat)
    page.execute_script "navigator.clipboard.writeText = async () => {}"

    answer = find(".message--assistant", text: "30 days.")
    within(answer) do
      click_on "Copy"
      assert_selector ".message__copy[data-copied]", text: "Copied"
    end
  end

  test "a rating stays the reader's own when the answer is redrawn for everyone, and can still be taken back" do
    visit chat_path(@chat)
    answer = @chat.messages.answers.last

    within("##{dom_id(answer)}") { click_on "Good reply" }
    assert_selector "##{dom_id(answer, :feedback)} button[aria-pressed=true]", text: "Good reply"

    mike = users(:mike_acme)
    answer.feedbacks.create!(user: mike, rating: :down)
    deliver capture_turbo_stream_broadcasts([ @chat, :messages ]) { Current.set(user: mike) { @chat.broadcast_turn } }
    assert_selector "##{dom_id(answer, :feedback)} button[aria-pressed=true]", text: "Good reply"

    within("##{dom_id(answer)}") { click_on "Good reply" }
    assert_selector "##{dom_id(answer, :feedback)} button[aria-pressed=false]", text: "Good reply"
    assert_equal [ mike ], answer.feedbacks.map(&:user)
  end
end
