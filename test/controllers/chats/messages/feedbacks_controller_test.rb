require "test_helper"

class Chats::Messages::FeedbacksControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:mike)
    @chat = users(:mike_acme).chats.start("Hello", model: ChatModel.default_for(users(:mike_acme)))
    respond(@chat)
    @answer = @chat.messages.where(role: "assistant").last
  end

  test "an answer carries rating buttons, and a rating is shown pressed" do
    get chat_path(@chat)
    assert_select "##{dom_id(@answer, :feedback)} button[aria-pressed=false]", text: "Good reply"

    post chat_message_feedback_path(@chat, @answer), params: { feedback: { rating: "up" } }, as: :turbo_stream
    assert_turbo_stream action: :update, target: dom_id(@answer, :feedback) do
      assert_select "button[aria-pressed=true]", text: "Good reply"
    end
    assert @answer.feedbacks.sole.up?

    get chat_path(@chat)
    assert_select "##{dom_id(@answer, :feedback)} button[aria-pressed=true]", text: "Good reply"

    delete chat_message_feedback_path(@chat, @answer), as: :turbo_stream
    assert_turbo_stream action: :update, target: dom_id(@answer, :feedback) do
      assert_select "button[aria-pressed=false]", text: "Good reply"
    end
  end

  test "a thumbs down is one click too, and either can be taken back" do
    post chat_message_feedback_path(@chat, @answer), params: { feedback: { rating: "down" } }
    assert_redirected_to chat_path(@chat, anchor: dom_id(@answer))
    assert @answer.feedbacks.sole.down?

    post chat_message_feedback_path(@chat, @answer), params: { feedback: { rating: "up" } }
    assert @answer.feedbacks.sole.up?

    delete chat_message_feedback_path(@chat, @answer)
    assert_empty @answer.feedbacks
  end

  test "a reader of a shared chat rates it too, but a stranger can't" do
    @chat.update!(project: projects(:budget))
    sign_in_as identities(:amy)
    post chat_message_feedback_path(@chat, @answer), params: { feedback: { rating: "up" } }
    assert_equal users(:amy_acme), @answer.feedbacks.sole.user

    @chat.update!(project: nil)
    post chat_message_feedback_path(@chat, @answer), params: { feedback: { rating: "up" } }
    assert_response :not_found
  end
end
