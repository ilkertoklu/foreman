require "test_helper"

class Profiles::MemoriesControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
    @user = users(:amy_acme)
  end

  test "an answer shows what it remembered, and forgetting it there takes the line away" do
    chat = @user.chats.start("I’m the finance manager, remember that", model: ChatModel.default_for(@user))
    stub_replies tool_call(:remember, content: "Finance manager."), "OK."
    respond(chat)

    get chat_path(chat)
    assert_select ".message--assistant .memory-note", /Remembered: Finance manager\./
    assert_select ".memory-note form[action=?]", profile_memory_path(@user.memories.sole)

    delete profile_memory_path(@user.memories.sole), headers: { "Referer" => chat_url(chat) }
    follow_redirect!
    assert_select ".memory-note", count: 0
  end

  test "one fact is forgotten" do
    memory = @user.memories.create!(content: "Finance manager.")
    kept = @user.memories.create!(content: "Based in Denver.")

    delete profile_memory_path(memory)

    assert_redirected_to profile_assistant_path(anchor: "memories")
    assert_equal [ kept ], @user.memories.reload
  end

  test "forgetting from under an answer goes back to the chat" do
    memory = @user.memories.create!(content: "Finance manager.")
    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user))

    delete profile_memory_path(memory), headers: { "Referer" => chat_url(chat) }

    assert_redirected_to chat_url(chat)
  end

  test "someone else's fact can't be forgotten" do
    memory = users(:mike_acme).memories.create!(content: "Works in sales.")

    delete profile_memory_path(memory)

    assert_response :not_found
    assert memory.reload
  end
end
