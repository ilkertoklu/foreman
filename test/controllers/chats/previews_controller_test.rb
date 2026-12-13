require "test_helper"

class Chats::PreviewsControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:globex)
    @user = users(:dana_globex)
  end

  test "a finished chat reads as the start of its answer, a failed run as its failure" do
    sign_in_as identities(:dana)

    get chat_preview_path(chats(:greeting), format: :json)
    assert_equal "Hello, how can I help you?", response.parsed_body["body"]

    get chat_preview_path(chats(:support_tickets_failed), format: :json)
    assert_equal({ "title" => "Open a support ticket couldn’t run", "body" => "The model provider is very busy right now. Try again in a little while." }, response.parsed_body)
  end

  test "a chat whose answer failed says why, and no device keeps a copy" do
    sign_in_as identities(:dana)
    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user))
    stub_replies RubyLLM::RateLimitError.new(nil)
    respond(chat)

    get chat_preview_path(chat, format: :json)

    assert_equal({ "title" => "Hello", "body" => "The model provider is too busy right now. Try again in a little while." }, response.parsed_body)
    assert_equal "no-store", response.headers["Cache-Control"]
  end

  test "an answer's apostrophes, quotes and ampersands read as written, not as HTML" do
    sign_in_as identities(:dana)
    chat = chats(:greeting)
    chat.post "Who replied?"
    stub_replies %(The **Denver** "R & D" team replied in < 5 minutes.)
    respond(chat)

    get chat_preview_path(chat, format: :json)
    assert_equal %(The Denver "R & D" team replied in < 5 minutes.), response.parsed_body["body"]
  end

  test "a teammate reading a project chat gets its answer's words without the links only its asker's tools found" do
    chat = @user.chats.start("Q3 report?", model: ChatModel.default_for(@user), project: projects(:globex_hq))
    stub_replies tool_call(:fake_tools_search_documents, query: "Q3"), "Report: https://drive.corp.example/docs/q3-sales"
    respond(chat)

    sign_in_as identities(:zoe)
    get chat_preview_path(chat, format: :json)
    assert_match "Report:", response.parsed_body["body"]
    assert_no_match "drive.corp.example", response.parsed_body["body"]

    sign_in_as identities(:dana)
    get chat_preview_path(chat, format: :json)
    assert_match "drive.corp.example", response.parsed_body["body"]
  end

  test "someone else's chat, or no session, gets no words" do
    chat = chats(:greeting)

    get chat_preview_path(chat, format: :json)
    assert_response :unauthorized

    sign_in_as identities(:zoe)
    get chat_preview_path(chat, format: :json)
    assert_response :not_found
  end
end
