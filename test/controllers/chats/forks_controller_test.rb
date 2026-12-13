require "test_helper"

class Chats::ForksControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    @amy, @mike = users(:amy_acme), users(:mike_acme)
    connect_fake_tools(@amy)
    @chat = @amy.chats.start("How are Q3 sales?", model: ChatModel.default_for(@amy), project: projects(:budget))
    stub_replies tool_call(:fake_tools_search_documents, query: "Q3"), "Revenue grew 18%: [Q3 Sales Report](https://drive.corp.example/docs/q3-sales)."
    respond(@chat)
    @answer = @chat.messages.answers.order(:id).last
  end

  test "a teammate's page shows the answer without her tools' results or links, and offers to ask again" do
    sign_in_as identities(:mike)
    get chat_path(@chat)

    assert_response :success
    assert_no_match "drive.corp.example", response.body
    assert_no_match "Revenue rose 18% over the previous quarter", response.body
    assert_select ".message--assistant .prose", /Revenue grew 18%: Q3 Sales Report/
    assert_select ".tool-group .tool-activity__status", /only Amy Young sees the result/
    assert_select ".tool-group .tool-call--withheld"
    assert_select ".sources--withheld form[action=?] button", chat_forks_path(@chat, message_id: @answer.id), text: /Ask again with my sources/
  end

  test "the asker's own page shows everything" do
    sign_in_as identities(:amy)
    get chat_path(@chat)

    assert_match "https://drive.corp.example/docs/q3-sales", response.body
    assert_select ".sources--withheld", count: 0
  end

  test "the teammate asks again in a chat of their own, and asking once more opens it again" do
    sign_in_as identities(:mike)

    assert_enqueued_with job: Chat::ResponseJob do
      post chat_forks_path(@chat, message_id: @answer.id)
    end
    fork = Chat.find_by!(creator: @mike, forked_from: @answer)
    assert_redirected_to chat_path(fork)
    assert fork.responding?
    assert_equal 1, @chat.messages.questions.count

    assert_no_difference -> { Chat.count } do
      post chat_forks_path(@chat, message_id: @answer.id)
    end
    assert_redirected_to chat_path(fork)

    get chat_path(@chat)
    assert_select ".sources--withheld a[href=?]", chat_path(fork), text: /You asked with your own sources/
  end

  test "the chat's creator has nothing to ask again" do
    sign_in_as identities(:amy)

    assert_no_difference -> { Chat.count } do
      post chat_forks_path(@chat, message_id: @answer.id)
    end
    assert_redirected_to chat_path(@chat)
    assert_equal "You can’t ask this again with your own sources.", flash[:alert]
  end

  test "nobody asks again in a chat they can't read" do
    @chat.update!(project: nil)
    sign_in_as identities(:mike)

    post chat_forks_path(@chat, message_id: @answer.id)
    assert_response :not_found
  end
end
