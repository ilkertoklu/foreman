require "test_helper"

class Chats::MessagesControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:globex)
    sign_in_as identities(:dana)
    @chat = chats(:greeting)
  end

  test "create posts a follow-up and resets the composer" do
    assert_enqueued_with job: Chat::ResponseJob do
      post chat_messages_path(@chat), params: { message: { content: "Keep going" } }, as: :turbo_stream
    end

    assert_turbo_stream action: :update, target: "composer"
    assert_equal "Keep going", @chat.reload.messages.last.content
  end

  test "files go with the message, or alone" do
    post chat_messages_path(@chat), params: { message: { content: "", files: [ "", fixture_file_upload("sales.csv") ] } },
      headers: { "Accept" => "text/vnd.turbo-stream.html" }

    message = @chat.reload.messages.last
    assert_equal "Look at the attached file.", message.content
    assert_equal [ "sales.csv" ], message.attachments.map { it.filename.to_s }
  end

  test "an unsupported file is refused with the reason, keeping the text" do
    assert_no_difference -> { @chat.messages.count } do
      post chat_messages_path(@chat), params: { message: { content: "Run this", files: [ fixture_file_upload("setup.exe") ] } },
        headers: { "Accept" => "text/vnd.turbo-stream.html" }
    end

    assert_response :unprocessable_content
    assert_match "setup.exe isn’t supported", response.body
    assert_match "Run this", response.body
  end

  test "a message sent while an answer is being written waits in the queue, and its sender can withdraw it" do
    hold(@chat)

    assert_no_difference -> { @chat.messages.count } do
      post chat_messages_path(@chat), params: { message: { content: "Be quick" } }, as: :turbo_stream
    end
    assert_response :success
    assert_select ".composer__error[hidden]"
    queued = @chat.queued_messages.sole
    assert_equal "Be quick", queued.content

    get chat_path(@chat)
    assert_select "#queued_message_#{queued.id}", /Be quick/ do
      assert_select ".message__queued-label", "Queued"
      assert_select "button", /Undo/
    end

    delete chat_queued_message_path(@chat, queued), as: :turbo_stream
    assert_response :success
    assert_empty @chat.queued_messages
    assert_select "#queue_chat_#{@chat.id}[hidden]"
  end

  test "only whoever queued a message sees it and can withdraw it" do
    hold(@chat)
    queued = @chat.queue("Dana's question", sender: users(:dana_globex))
    @chat.update!(project: projects(:globex_hq))

    sign_in_as identities(:zoe)
    get chat_path(@chat)
    assert_response :success
    assert_select "#queued_message_#{queued.id}", count: 0
    delete chat_queued_message_path(@chat, queued)
    assert_response :not_found
    assert_equal [ queued ], @chat.queued_messages
  end

  test "the composer offers the models with their credits per answer, and a follow-up can switch" do
    get chat_path(@chat)
    assert_select "#composer_models_trigger[aria-label='Model: Sample Model'][title='≈ 0.25 credits per answer']"
    assert_select "#composer_models label:has(input[name='message[model]'][value='fake:fake-model'][checked])" do
      assert_select ".model-picker__title", /Sample Model\s+Recommended/
      assert_select ".model-picker__rate", "≈ 0.25 credits per answer"
    end
    assert_select "#composer_models .model-picker__efforts[hidden]"

    post chat_messages_path(@chat), params: { message: { content: "Go on", model: "fake:fake-model" } }, as: :turbo_stream
    assert_equal "Go on", @chat.reload.messages.last.content
  end

  test "a follow-up can ask the model to think harder, and the chat keeps it" do
    with_thinker do
      post chat_messages_path(@chat), params: { message: { content: "Think hard", model: "fake:fake-thinker", thinking_effort: "high" } }, as: :turbo_stream
      assert_equal "high", @chat.reload.thinking_effort
      assert_select "#composer_efforts input[name='message[thinking_effort]'][value=high][checked]"

      get chat_path(@chat)
      assert_select "#composer_models_trigger[aria-label='Model: Sample Thinker, thinking level: High'] .model-picker__effort-name", "High"
      assert_select "#composer_efforts label:not([hidden]) input[name='message[thinking_effort]']", count: 4
      assert_select "#composer_efforts input[value=high][checked]"
    end
  end

  test "a follow-up turns the chat's web search on or off" do
    accounts(:globex).update!(web_search_enabled: true)

    post chat_messages_path(@chat), params: { message: { content: "What’s the latest news?", web_search: "1" } }, as: :turbo_stream
    assert @chat.reload.web_search?
    assert_select "input[name='message[web_search]'][checked]"

    stub_replies "Rates held steady today."
    respond(@chat)
    post chat_messages_path(@chat), params: { message: { content: "Thanks", web_search: "0" } }, as: :turbo_stream
    assert_not @chat.reload.web_search?
  end
end
