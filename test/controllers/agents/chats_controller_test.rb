require "test_helper"

class Agents::ChatsControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
  end

  test "chat with an agent from its page" do
    post agent_chats_path(agents(:daily_summary)), params: { chat: { content: "What’s open today?" } }

    chat = Chat.last
    assert_redirected_to chat_path(chat)
    assert_equal agents(:daily_summary), chat.agent
    assert_not chat.run?
  end

  test "files sent to an agent reach its chat" do
    post agent_chats_path(agents(:daily_summary)), params: { chat: { content: "", files: [ fixture_file_upload("invoice.pdf", "application/pdf") ] } }

    assert_equal [ "invoice.pdf" ], Chat.last.messages.first.attachments.map { it.filename.to_s }
  end

  test "a refused file on an agent's page keeps the typed message" do
    post agent_chats_path(agents(:daily_summary)), params: { chat: { content: "Summarize this", files: [ fixture_file_upload("setup.exe") ] } }

    assert_response :unprocessable_content
    assert_select ".composer__error", /setup.exe isn’t supported/
    assert_select "textarea.composer__input", "Summarize this"
  end

  test "an agent in no project can't be chatted with by teammates" do
    sign_in_as identities(:mike)

    assert_no_difference -> { Chat.count } do
      post agent_chats_path(agents(:daily_summary)), params: { chat: { content: "Hello" } }
    end
    assert_response :not_found
  end
end
