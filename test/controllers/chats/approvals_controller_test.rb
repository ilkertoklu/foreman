require "test_helper"

class Chats::ApprovalsControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:globex)
    sign_in_as identities(:dana)
    @chat = chats(:ticket_request)
  end

  test "the chat shows an approval card with the exact input, in words and as sent" do
    get chat_path(@chat)

    assert_select ".approval__status", "Waiting for your approval · Fake Tools"
    assert_select ".approval__request", "Open ticket: Invoice PDF won’t open"
    assert_select ".approval__actions .approval__assurance", "It runs with exactly these details."
    assert_equal [ "Title", "Body" ], css_select(".approval__fields dt").map(&:text)
    assert_equal [ "Invoice PDF won’t open", "Atlas Grocers" ], css_select(".approval__fields dd").map(&:text)
    assert_select "details.approval__raw:not([open]) .approval__arguments", /"title": "Invoice PDF won’t open"/
    assert_select ".chat-status--waiting_for_approval"
  end

  test "a field shows its whole text, markup as written and never run" do
    body = "<script>alert(1)</script> #{"long line " * 400}end"
    @chat.undecided_tool_calls.sole.update!(arguments: { "title" => "New", "body" => body })

    get chat_path(@chat)

    assert_select ".approval__fields dd", text: body
    assert_select ".approval script", count: 0
  end

  test "input without named fields is shown as sent, already open" do
    @chat.undecided_tool_calls.sole.update!(arguments: [ "New", "Note" ])

    get chat_path(@chat)

    assert_select ".approval__fields", count: 0
    assert_select "details.approval__raw[open] .approval__arguments", /"New"/
  end

  test "loosening for the chat sits on its own row below Approve and Deny, and nothing loosens the connection" do
    get chat_path(@chat)

    assert_equal [ "Approve", "Deny" ], css_select(".approval__actions > .approval__answer > form button").map(&:text)
    assert_select ".approval__actions > .approval__allow button", text: /Allow for this chat/
    assert_select ".approval__allow button", 1
    assert_no_match "always", response.body
  end

  test "a deletion's card offers no way to allow it for the chat, and says why" do
    @chat = users(:dana_globex).chats.start("Delete ticket", model: ChatModel.default_for(users(:dana_globex)), permission_mode: "ask")
    stub_replies tool_call(:fake_tools_delete_ticket, number: "1042"), "OK."
    respond(@chat)

    get chat_path(@chat)

    assert_select ".approval__allow", count: 0
    assert_select ".approval__note", /Tools that can delete, share or change access wait for your approval every time\./
    assert_select ".approval__note", text: /Allow everything/, count: 0

    accounts(:globex).update!(allow_everything_enabled: true)
    get chat_path(@chat)
    assert_select ".approval__note", /run without asking only when “Allow everything” is on/
  end

  test "allowing a deletion for the chat is refused, and nothing is decided" do
    @chat = users(:dana_globex).chats.start("Delete ticket", model: ChatModel.default_for(users(:dana_globex)), permission_mode: "ask")
    stub_replies tool_call(:fake_tools_delete_ticket, number: "1042"), "OK."
    respond(@chat)
    tool_call = @chat.undecided_tool_calls.sole

    post chat_tool_call_approval_path(@chat, tool_call), params: { in_chat: "1" }

    assert_response :forbidden
    assert_equal "pending", tool_call.reload.approval
    assert_empty @chat.reload.allowed_tool_names
  end

  test "an approval sent from a card made before connections stopped remembering allows only that call" do
    tool_call = @chat.undecided_tool_calls.sole
    post chat_tool_call_approval_path(@chat, tool_call), params: { always: "1" }

    assert_equal "approved", tool_call.reload.approval
    assert_empty @chat.reload.allowed_tool_names
  end

  test "an approved change stays in the chat as a quiet card that says who approved it, with nothing left to press" do
    tool_call = @chat.undecided_tool_calls.sole
    post chat_tool_call_approval_path(@chat, tool_call)
    stub_replies "Opened."
    perform_enqueued_jobs only: Chat::ResponseJob

    get chat_path(@chat)

    assert_select "##{dom_id(tool_call)}.approval--signed" do
      assert_select ".approval__status", "Approved · Fake Tools"
      assert_select ".approval__request", "Open ticket: Invoice PDF won’t open"
      assert_select ".approval__fields dd", 2
      assert_select ".approval__outcome", "Dana Adams approved · done"
      assert_select "form", count: 0
    end
  end

  test "a draft reads as the message it would send, with whom it goes to above its text, which its decider may edit" do
    tool_call = send_message

    get chat_path(@chat)

    assert_equal [ "To", "Subject" ], css_select(".approval__mail .approval__address dt").map(&:text)
    assert_select ".approval__mail textarea.approval__editor[name=draft][required][aria-label=Body][form=?]", dom_id(tool_call, :approval),
      text: "Hi Mark,\ntoday’s decisions are attached."
    assert_select "form##{dom_id(tool_call, :approval)}[action=?]", chat_tool_call_approval_path(@chat, tool_call)
    assert_select ".approval__allow button[name=in_chat][value='1'][form=?]", dom_id(tool_call, :approval), text: /Allow for this chat/
    assert_select ".approval__params", count: 0
  end

  test "once approved, a draft's record shows the text that went, its lines kept as written" do
    tool_call = send_message

    post chat_tool_call_approval_path(@chat, tool_call), params: { draft: "Hi Mark,\r\nthe decisions are attached." }
    get chat_path(@chat)

    assert_equal [ "Hi Mark,\nthe decisions are attached." ], css_select("##{dom_id(tool_call)}.approval--signed .approval__mail-text").map(&:text)
    assert_select ".approval__editor", count: 0
  end

  test "a draft approved for the rest of the chat goes with the text as edited" do
    tool_call = send_message

    post chat_tool_call_approval_path(@chat, tool_call), params: { draft: "A short note.", in_chat: "1" }

    assert_equal({ "to" => "mark@example.com", "subject" => "Decisions", "body" => "A short note." }, Decision.new(tool_call.reload).edited_arguments)
    assert_includes @chat.reload.allowed_tool_names, "fake_tools_send_message"
  end

  test "someone who doesn't decide can't change a draft" do
    tool_call = send_message
    @chat.update!(project: projects(:globex_hq))
    sign_in_as identities(:zoe)

    post chat_tool_call_approval_path(@chat, tool_call), params: { draft: "Some other text" }

    assert_redirected_to decisions_url
    assert_equal "Hi Mark,\ntoday’s decisions are attached.", Decision.new(tool_call.reload).edited_arguments["body"]
    assert @chat.reload.waiting_for_approval?
  end

  test "the card offers a reason that goes with the denial" do
    tool_call = @chat.undecided_tool_calls.sole
    get chat_path(@chat)

    assert_select "form##{dom_id(tool_call, :denial)}[action=?]", chat_tool_call_denial_path(@chat, tool_call)
    assert_select ".approval__reason textarea[name=reason][form=?][maxlength=500]", dom_id(tool_call, :denial)
  end

  test "a denial with a reason stays on the card" do
    tool_call = @chat.undecided_tool_calls.sole

    assert_enqueued_with job: Chat::ResponseJob do
      post chat_tool_call_denial_path(@chat, tool_call), params: { reason: "Let’s talk to the team first." }
    end
    assert_redirected_to chat_path(@chat)
    assert_equal "Let’s talk to the team first.", Decision.new(tool_call.reload).denial_reason

    get chat_path(@chat)
    assert_select ".approval:not(.approval--signed)", count: 0
    assert_select ".approval--signed .approval__status", "Denied · Fake Tools"
    assert_select ".approval--signed .approval__outcome", "Dana Adams denied · Let’s talk to the team first."
    assert_select ".approval--signed .approval__actions", count: 0
    assert_select ".approval--signed .approval__reason", count: 0
  end

  test "a denial without a reason reads as before" do
    post chat_tool_call_denial_path(@chat, @chat.undecided_tool_calls.sole)

    get chat_path(@chat)
    assert_select ".approval--signed .approval__outcome", "Dana Adams denied"
  end

  test "a decided call can't be decided again" do
    tool_call = @chat.undecided_tool_calls.sole
    post chat_tool_call_denial_path(@chat, tool_call)

    post chat_tool_call_approval_path(@chat, tool_call)
    assert_redirected_to chat_path(@chat)
    assert_equal "Someone has already decided on this action.", flash[:notice]
    assert_equal "denied", tool_call.reload.approval
  end

  test "a decision made on the chat page is answered in place with the card as decided, without waiting for the live update" do
    tool_call = @chat.undecided_tool_calls.sole

    post chat_tool_call_approval_path(@chat, tool_call), headers: from_a_page(chat_url(@chat))

    assert_response :ok
    assert_equal "text/vnd.turbo-stream.html", response.media_type
    assert_equal "approved", tool_call.reload.approval
    assert_select "turbo-stream[action=replace][method=morph][target=?][data-sent-at]", dom_id(tool_call.message) do
      assert_select "template .approval--signed .approval__status", /Approved/
      assert_select "template .approval form", count: 0
    end
    assert_select "turbo-stream[target=toaster]", count: 0
  end

  test "a decision already made, sent again from the chat page, says so in place" do
    tool_call = @chat.undecided_tool_calls.sole
    post chat_tool_call_denial_path(@chat, tool_call), headers: from_a_page(chat_url(@chat))

    post chat_tool_call_approval_path(@chat, tool_call), headers: from_a_page(chat_url(@chat))

    assert_select "turbo-stream[action=append][target=toaster] template .toast__message", "Someone has already decided on this action."
    assert_equal "denied", tool_call.reload.approval
  end

  test "a decision made on Decisions goes back to Decisions for the next one" do
    post chat_tool_call_approval_path(@chat, @chat.undecided_tool_calls.sole), headers: from_a_page(decisions_url)

    assert_redirected_to decisions_url
  end

  test "new messages wait until the decision" do
    assert_no_difference -> { @chat.messages.count } do
      post chat_messages_path(@chat), params: { message: { content: "Never mind" } }, as: :turbo_stream
    end
  end

  test "someone else can't decide" do
    sign_in_as identities(:zoe)

    post chat_tool_call_approval_path(@chat, @chat.undecided_tool_calls.sole)
    assert_redirected_to decisions_url
    assert @chat.reload.waiting_for_approval?
  end

  test "a teammate who can read the chat in its project still can't decide" do
    @chat.update!(project: projects(:globex_hq))
    sign_in_as identities(:zoe)

    post chat_tool_call_approval_path(@chat, @chat.undecided_tool_calls.sole)
    assert_redirected_to decisions_url
    post chat_tool_call_denial_path(@chat, @chat.undecided_tool_calls.sole)
    assert_redirected_to decisions_url
    assert @chat.reload.waiting_for_approval?
  end

  private
    def from_a_page(url)
      { "Accept" => "text/vnd.turbo-stream.html, text/html, application/xhtml+xml", "Referer" => url }
    end

    def send_message
      @chat.undecided_tool_calls.sole.tap do
        it.update!(name: "fake_tools_send_message", arguments: { "to" => "mark@example.com", "subject" => "Decisions", "body" => "Hi Mark,\ntoday’s decisions are attached." })
      end
    end
end
