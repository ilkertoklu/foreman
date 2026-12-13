require "test_helper"

class Chats::SideChatsControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
    @amy = users(:amy_acme)
    @chat = @amy.chats.start("Summarize the budget draft", model: ChatModel.default_for(@amy))
  end

  test "asking about a chat starts a side chat beside it and opens it" do
    assert_difference -> { @chat.side_chats.count } do
      post chat_side_chats_path(@chat), params: { chat: { content: "Which line is the biggest?" } }
    end

    side_chat = @chat.side_chats.sole
    assert_redirected_to chat_path(side_chat)
    assert_equal "Which line is the biggest?", side_chat.messages.questions.sole.content
  end

  test "an empty question starts nothing and asks for one" do
    assert_no_difference -> { Chat.count } do
      post chat_side_chats_path(@chat), params: { chat: { content: " " } }
    end
    assert_response :unprocessable_content
    assert_select ".composer__error", /Write a message first/
  end

  test "the panel lists a chat's side chats, latest first" do
    first = @chat.start_side_chat("First question", model: ChatModel.default_for(@amy))
    latest = @chat.start_side_chat("Last question", model: ChatModel.default_for(@amy))

    get chat_side_chats_path(@chat)

    assert_select ".side-chats__row", 2
    assert_select ".side-chats__row:first-child .side-chats__title", latest.display_title
    assert_select ".side-chats__row[href=?]", chat_path(first)
  end

  test "in the panel's frame a side chat shows without the jump panel and the bar, and on its own page with them and its main chat" do
    side_chat = @chat.start_side_chat("Which line is the biggest?", model: ChatModel.default_for(@amy))

    get chat_path(side_chat), headers: { "Sec-Fetch-Dest" => "iframe" }
    assert_select "#jump_panel", 0
    assert_select "header.bar", 0
    assert_select "main.chat-main--framed[data-controller~=framed-in-panel]"
    assert_select "#chat_panel", 0

    get chat_path(side_chat), headers: { "X-Framed-In-Panel" => "1" }
    assert_select "header.bar", 0

    get chat_path(side_chat)
    assert_select "header.bar"
    assert_select ".chat-head__context a[href=?]", chat_path(@chat), text: @chat.display_title
    assert_select "#chat_panel", 0
  end

  test "only the chat's own person asks beside it" do
    sign_in_as identities(:mike)

    post chat_side_chats_path(@chat), params: { chat: { content: "Someone else’s chat" } }

    assert_response :not_found
    assert_empty @chat.side_chats
  end
end
