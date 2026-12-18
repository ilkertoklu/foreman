require "test_helper"

class Chats::AnswersControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
    @user = users(:amy_acme)
    @chat = @user.chats.start("Prepare a quote", model: ChatModel.default_for(@user))
    stub_replies tool_call(:ask_person, question: "Which price should I use?", options: [ { label: "List", then: "I’ll send it at the list price." }, { label: "Promotion", then: "I’ll send it at the promotion price." } ], recommended: 1, reason: "The promotion is still running."),
      "OK."
    respond(@chat)
    @tool_call = @chat.undecided_tool_calls.sole
  end

  test "the chat shows the question card with an answer for each option" do
    get chat_path(@chat)

    assert_select ".question .approval__request", "Which price should I use?"
    assert_select ".question .approval__status", "A question for you"
    assert_select "form[action=?]", chat_tool_call_answer_path(@chat, @tool_call), count: 3
    assert_select "form[action=?] input[name=choice][value='2']", chat_tool_call_answer_path(@chat, @tool_call)
    assert_select ".question__option", 2
    assert_select ".question__option[aria-keyshortcuts]", 0
    assert_select "form##{dom_id(@tool_call, :denial)}[action=?]", chat_tool_call_denial_path(@chat, @tool_call)
    assert_select "textarea[name=text]"
    assert_select ".question .approval__reason textarea[name=reason][form=?]", dom_id(@tool_call, :denial)
    assert_select ".chat-status__waiting:not(.chat-status__waiting--others)", "Waiting for your answer."
  end

  test "a teammate reading the chat sees the question waiting on its creator, quiet, with nothing to answer" do
    @chat.update!(project: projects(:budget))
    sign_in_as identities(:mike)

    get chat_path(@chat)

    assert_select ".chat-main--readonly .question.approval--others .approval__status", "Waiting for Amy Young to answer"
    assert_select ".question div.question__option", 2
    assert_select ".question form, .question textarea", count: 0
    assert_select ".chat-status__waiting.chat-status__waiting--others", "Waiting for Amy Young to answer before it can go on."
  end

  test "choosing an option answers it and the chat goes on" do
    assert_enqueued_with job: Chat::ResponseJob do
      post chat_tool_call_answer_path(@chat, @tool_call), params: { choice: "2" }
    end

    assert_redirected_to chat_path(@chat)
    assert @chat.reload.responding?

    perform_enqueued_jobs
    assert_match "The person chose option 2: Promotion.", @chat.messages.where(role: "tool").sole.content
  end

  test "a second answer finds it answered" do
    post chat_tool_call_answer_path(@chat, @tool_call), params: { choice: "1" }
    post chat_tool_call_answer_path(@chat, @tool_call), params: { choice: "2" }

    assert_equal "Someone has already answered this question.", flash[:notice]
    perform_enqueued_jobs
    assert_match "The person chose option 1", @chat.messages.where(role: "tool").sole.content
  end

  test "an answer given on the chat page comes back with the question's message as answered" do
    post chat_tool_call_answer_path(@chat, @tool_call), params: { choice: "2" },
      headers: { "Accept" => "text/vnd.turbo-stream.html, text/html, application/xhtml+xml", "Referer" => chat_url(@chat) }

    assert_select "turbo-stream[action=replace][method=morph][target=?][data-sent-at]", dom_id(@tool_call.message) do
      assert_select "template .question", count: 0
    end
  end

  test "an empty answer asks for one" do
    post chat_tool_call_answer_path(@chat, @tool_call), params: { text: " " }

    assert_equal "Pick an option or write your answer.", flash[:alert]
    assert @chat.reload.waiting_for_approval?
  end

  test "an empty answer on the chat page asks for one in place, leaving what was typed in the card" do
    post chat_tool_call_answer_path(@chat, @tool_call), params: { text: " " },
      headers: { "Accept" => "text/vnd.turbo-stream.html, text/html, application/xhtml+xml", "Referer" => chat_url(@chat) }

    assert_response :ok
    assert_select "turbo-stream[action=append][target=toaster] template .toast--alert .toast__message", "Pick an option or write your answer."
    assert @chat.reload.waiting_for_approval?
  end

  test "a change waiting for approval can't be answered as a question" do
    connect_fake_tools(@user)
    other = @user.chats.start("Open ticket", model: ChatModel.default_for(@user), permission_mode: "ask")
    stub_replies tool_call(:fake_tools_create_ticket, title: "New", body: "Note"), "OK."
    respond(other)

    post chat_tool_call_answer_path(other, other.undecided_tool_calls.sole), params: { choice: "1" }

    assert other.reload.waiting_for_approval?
  end

  test "someone else can't answer it" do
    sign_in_as identities(:mike)

    post chat_tool_call_answer_path(@chat, @tool_call), params: { choice: "1" }

    assert_redirected_to decisions_url
    assert @chat.reload.waiting_for_approval?
  end
end
