require "test_helper"

class ServerQuestionsTest < ActionDispatch::IntegrationTest
  INVOICE = {
    mode: "form", message: "Which invoice should I open?",
    requestedSchema: {
      type: "object", required: %w[ number ],
      properties: {
        number: { type: "integer", title: "Invoice number", description: "The number at the top of the invoice." },
        note: { type: "string", title: "Note" },
        urgent: { type: "boolean", title: "Urgent" },
        currency: { type: "string", title: "Currency", oneOf: [ { const: "usd", title: "US dollar" }, { const: "eur", title: "Euro" } ] },
        labels: { type: "array", title: "Labels", items: { type: "string", enum: %w[ refund invoice ] } }
      }
    }
  }.freeze

  setup do
    within_account accounts(:acme)
    @amy = users(:amy_acme)
    fake_tools.asking("open_invoice", "Opens an invoice.", { "invoice" => INVOICE }, title: "Open invoice") { "Invoice opened." }
    fake_tools.asking("send_invoice", "Sends the invoice to the customer.", { "copy" => {
      mode: "form", message: "Who should get a copy?", requestedSchema: { type: "object", properties: { to: { type: "string", enum: %w[ billing sales ] } }, required: %w[ to ] }
    } }, title: "Send invoice", read_only: false, destructive: false) { "Sent." }
    fake_tools.asking("connect_bank", "Connects the bank.", { "login" => { mode: "url", message: "Sign in at the bank", url: "https://bank.example.com/login?request=7" } },
      title: "Connect bank") { "Connected." }
    connect_fake_tools(@amy)
    @chat = @amy.chats.start("Open the invoice", model: ChatModel.default_for(@amy), permission_mode: "ask")
    sign_in_as identities(:amy)
  end

  test "whoever decides gets the amber card with the server's fields, the reason box and the source in the status line" do
    ask
    tool_call = @chat.undecided_tool_calls.sole

    get chat_path(@chat)

    assert_select ".server-question:not(.approval--others)" do
      assert_select ".approval__status", "A question for you · Fake Tools"
      assert_select ".approval__request", "Which invoice should I open?"
      assert_select ".approval__note", /Fake Tools needs some details from you\./
      assert_select "form[action=?]", chat_tool_call_answer_path(@chat, tool_call) do
        assert_select "input[name='answer[number]'][type=number][step='1'][required]"
        assert_select "input[name='answer[note]'][type=text]:not([required])"
        assert_select "input[name='answer[urgent]'][type=checkbox][value=true]"
        assert_select "select[name='answer[currency]'] option[value=eur]", "Euro"
        assert_select "input[name='answer[labels][]'][type=checkbox]", 2
        assert_select "input[name=question_id]"
      end
      assert_select "form##{dom_id(tool_call, :denial)}[action=?]", chat_tool_call_denial_path(@chat, tool_call)
      assert_select "textarea[name=reason][form=?]", dom_id(tool_call, :denial)
      assert_select "button[form=?]", dom_id(tool_call, :answer), "Send"
    end
    assert_select ".chat-status__waiting:not(.chat-status__waiting--others)"
  end

  test "an answer goes on to the chat" do
    ask
    tool_call = @chat.undecided_tool_calls.sole

    assert_enqueued_with job: Chat::ResponseJob do
      post chat_tool_call_answer_path(@chat, tool_call), params: { question_id: question_id, answer: { number: "42", urgent: "true", labels: [ "", "refund" ] } }
    end

    assert_redirected_to chat_path(@chat)
    assert_equal @amy.id, Decision.new(tool_call.reload).decided_by_id
  end

  test "an answer the question can't take is refused, saying why" do
    ask

    post chat_tool_call_answer_path(@chat, @chat.undecided_tool_calls.sole), params: { question_id: question_id, answer: { number: "forty" } }

    assert_redirected_to chat_path(@chat)
    assert_equal "Your answer doesn’t fit this question. Check the fields and try again.", flash[:alert]
  end

  test "a second answer finds it answered" do
    ask
    tool_call = @chat.undecided_tool_calls.sole
    asked = question_id

    post chat_tool_call_answer_path(@chat, tool_call), params: { question_id: asked, answer: { number: "1" } }
    post chat_tool_call_answer_path(@chat, tool_call), params: { question_id: asked, answer: { number: "2" } }

    assert_equal "Someone has already answered this question.", flash[:notice]
  end

  test "declining with a reason closes the question" do
    ask
    tool_call = @chat.undecided_tool_calls.sole

    assert_enqueued_with job: Chat::ResponseJob do
      post chat_tool_call_denial_path(@chat, tool_call), params: { question_id: question_id, reason: "This invoice was canceled." }
    end

    assert_redirected_to chat_path(@chat)
    assert Decision.new(tool_call.reload).server_question_declined?
  end

  test "a settled question says who answered it, or who closed it and why" do
    ask
    answered = @chat.undecided_tool_calls.sole
    stub_replies "Invoice opened."
    @chat.answer_question(answered, { number: "42" }, by: @amy)
    perform_enqueued_jobs
    @chat.post "Open one more invoice"
    ask
    declined = @chat.undecided_tool_calls.sole
    stub_replies "All right."
    @chat.decide(declined, approved: false, reason: "This invoice was canceled.", by: @amy)
    perform_enqueued_jobs

    get chat_path(@chat)

    assert_select "##{dom_id(answered)} .tool-call__status", "Amy Young answered · done"
    assert_select "##{dom_id(declined)} .tool-call__status", "Amy Young closed it without answering · This invoice was canceled."
  end

  test "a change approved first asks its question with the server's choices" do
    stub_replies tool_call(:fake_tools_send_invoice), "OK."
    respond(@chat)
    tool_call = @chat.undecided_tool_calls.sole
    @chat.decide(tool_call, approved: true, by: @amy)
    perform_enqueued_jobs

    get chat_path(@chat)

    assert_select ".server-question .question__option", 2
    assert_select ".server-question form[action=?] input[name='answer[to]'][value=sales]", chat_tool_call_answer_path(@chat, tool_call)
  end

  test "a page to open shows its whole address" do
    stub_replies tool_call(:fake_tools_connect_bank), "OK."
    respond(@chat)

    get chat_path(@chat)

    assert_select ".server-question__url a[href=?][target=_blank][rel~=noopener]", "https://bank.example.com/login?request=7", "https://bank.example.com/login?request=7"
    assert_select ".server-question button", "I opened the page"
    assert_select ".server-question .approval__note", /needs you to open a page\./
  end

  private
    def ask
      stub_replies tool_call(:fake_tools_open_invoice), "OK."
      respond(@chat)
    end

    def question_id
      @chat.pending_questions.reject(&:approval?).sole.id
    end
end
