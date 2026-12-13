require "test_helper"

class Chats::AttachmentsControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    connect_fake_tools(users(:amy_acme))
    @chat = users(:amy_acme).chats.start("Look at this invoice", model: ChatModel.default_for(users(:amy_acme)), files: [ fixture_file_upload("invoice.pdf"), fixture_file_upload("sales.csv") ])
    @pdf, @csv = @chat.messages.first.attachments.sort_by { it.filename.to_s }
  end

  test "the creator opens PDFs in the browser and downloads other files" do
    sign_in_as identities(:amy)

    get chat_attachment_path(@chat, @pdf)
    assert_response :success
    assert_equal "application/pdf", response.media_type
    assert_match "inline", response.headers["Content-Disposition"]
    assert_equal "nosniff", response.headers["X-Content-Type-Options"]

    get chat_attachment_path(@chat, @csv)
    assert_match "attachment", response.headers["Content-Disposition"]
  end

  test "teammates read files of chats shared in a project only" do
    sign_in_as identities(:mike)

    get chat_attachment_path(@chat, @pdf)
    assert_response :not_found

    @chat.update!(project: projects(:budget))
    get chat_attachment_path(@chat, @pdf)
    assert_response :success
  end

  test "files a tool made download under the same rules" do
    output = made_file(@chat)

    sign_in_as identities(:amy)
    get chat_attachment_path(@chat, output)
    assert_response :success
    assert_equal FileText::EXCEL, response.media_type
    assert_match "attachment", response.headers["Content-Disposition"]

    sign_in_as identities(:mike)
    get chat_attachment_path(@chat, output)
    assert_response :not_found
  end

  test "a guest never downloads a file a tool made, nor anyone through another chat" do
    chat = users(:amy_acme).chats.start("Excel ver", model: ChatModel.default_for(users(:amy_acme)), project: projects(:budget))
    chat.show_to_guests
    sheet = made_file(chat)
    guest = users(:customer_acme)

    sign_in_as identities(:mike)
    get chat_attachment_path(chat, sheet)
    assert_response :success

    sign_in_as identities(:amy)
    get chat_attachment_path(@chat, sheet)
    assert_response :not_found

    sign_in_as guest.identity
    get chat_attachment_path(chat, sheet)
    assert_response :not_found
  end

  test "a file a tool made is the asker's until its answer comes, like the answer itself" do
    unanswered_chat = users(:amy_acme).chats.start("Report on Q3 sales", model: ChatModel.default_for(users(:amy_acme)), project: projects(:budget))
    answered_chat = users(:amy_acme).chats.start("Report on Q2 sales", model: ChatModel.default_for(users(:amy_acme)), project: projects(:budget))
    unanswered = made_file(unanswered_chat, answer: RuntimeError.new("The provider didn’t respond"))
    answered = made_file(answered_chat)

    sign_in_as identities(:mike)
    get chat_attachment_path(unanswered_chat, unanswered)
    assert_response :not_found
    get chat_attachment_path(answered_chat, answered)
    assert_response :success

    sign_in_as identities(:amy)
    get chat_attachment_path(unanswered_chat, unanswered)
    assert_response :success
  end

  test "a file can't be read through another chat" do
    other = users(:amy_acme).chats.start("Another chat", model: ChatModel.default_for(users(:amy_acme)))
    sign_in_as identities(:amy)

    get chat_attachment_path(other, @pdf)
    assert_response :not_found
  end

  test "other accounts can't read files" do
    @chat.update!(project: projects(:budget))
    sign_in_as identities(:zoe)
    within_account accounts(:globex)

    get chat_attachment_path(@chat, @pdf)
    assert_response :not_found
  end

  private
    def made_file(chat, answer: "The report is ready.")
      stub_replies tool_call(:fake_tools_search_documents, query: "sales"), answer
      answer.is_a?(Exception) ? assert_raises(answer.class) { respond(chat) } : respond(chat)
      chat.tool_calls.sole.result.attachments.attach(io: file_fixture("transactions.xlsx").open, filename: "Report.xlsx", content_type: FileText::EXCEL)
      chat.made_files.values.flatten.sole
    end
end
