require "test_helper"

class Chats::Messages::RetriesControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
    @chat = users(:amy_acme).chats.start("Hello", model: ChatModel.default_for(users(:amy_acme)))
    respond(@chat)
    @question, @answer = @chat.messages.to_a
  end

  test "an answer offers copy, the two ratings and answering again, in that order; a question offers copy and asking again" do
    get chat_path(@chat)

    assert_select ".message__actions", count: 0, text: /Edit/
    assert_equal [ "Copy", "Good reply", "Bad reply", "Answer again" ], css_select("##{dom_id(@answer)} .message__actions button").map { it.text.strip }
    assert_select "##{dom_id(@answer)}[tabindex='-1'] .message__actions" do
      assert_select "form.message__retry[action=?][data-action='formdata->picked-model#include'][data-turbo-confirm^=?]",
        chat_message_retry_path(@chat, @answer), "Answer this question again?"
    end
    assert_equal [ "Copy", "Ask again" ], css_select("##{dom_id(@question)} .message__actions button").map { it.text.strip }
    assert_select "##{dom_id(@question)}[tabindex='-1'][data-controller=clipboard] .message__actions" do
      assert_select "form.message__retry[action=?][data-turbo-confirm^=?]", chat_message_retry_path(@chat, @question), "Ask this question again?"
    end
    assert_select ".chat-status__actions", count: 0
  end

  test "asking a question again drops what came after it and answers it anew" do
    assert_enqueued_with job: Chat::ResponseJob do
      post chat_message_retry_path(@chat, @question)
    end

    assert_redirected_to chat_path(@chat)
    assert_equal [ @question ], @chat.reload.messages.to_a
  end

  test "answering again from an answer asks its question again, with the model picked in the reply box" do
    with_thinker do
      post chat_message_retry_path(@chat, @answer), params: { model: "fake:fake-thinker" }
    end

    assert_equal [ @question ], @chat.reload.messages.to_a
    assert_equal "fake-thinker", @chat.model.model_id
  end

  test "a failed answer offers to try again, which goes on from where it stopped" do
    @chat.update!(status: :failed, reply_error: "The model provider is too busy right now.")

    get chat_path(@chat)
    assert_select ".chat-status .alert form.chat-status__actions[action=?][data-action='formdata->picked-model#include']:not([data-turbo-confirm]) button",
      chat_message_retry_path(@chat, @question), text: "Try again"

    assert_enqueued_with job: Chat::ResponseJob do
      post chat_message_retry_path(@chat, @question)
    end
    assert @chat.reload.responding?
    assert_equal [ @question, @answer ], @chat.messages.to_a
  end

  test "nothing is asked again while an answer runs" do
    hold(@chat)

    post chat_message_retry_path(@chat, @question)

    assert_equal "You can ask again once the previous reply is done.", flash[:alert]
    assert_equal 2, @chat.reload.messages.count
  end

  test "a teammate reading the chat in a project can't ask it again" do
    @chat.update!(project: projects(:budget))
    sign_in_as identities(:mike)

    post chat_message_retry_path(@chat, @question)

    assert_response :not_found
  end
end
