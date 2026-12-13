require "test_helper"

class Chat::SideChatsTest < ActiveSupport::TestCase
  setup do
    @amy = users(:amy_acme)
    @chat = @amy.chats.start("Summarize the budget draft", model: ChatModel.default_for(@amy), project: projects(:budget))
    stub_replies "Rent, salaries and marketing."
    respond(@chat)
  end

  test "a side chat reads the main chat and adds nothing to it" do
    stub_replies "Rent is the biggest line."
    side_chat = @chat.start_side_chat("Which line is the biggest?", model: ChatModel.default_for(@amy))
    respond(side_chat)

    assert_equal [ @amy, @chat, nil ], [ side_chat.creator, side_chat.main_chat, side_chat.project ]
    assert_match "This is a side chat", sent_instructions(side_chat)
    assert_match "Question · ", sent_instructions(side_chat)
    assert_match "Summarize the budget draft", sent_instructions(side_chat)
    assert_match "Rent, salaries and marketing.", sent_instructions(side_chat)
    assert_equal [ "Summarize the budget draft", "Rent, salaries and marketing." ], @chat.reload.messages.order(:id).pluck(:content)
    assert_equal [ "Which line is the biggest?", "Rent is the biggest line." ], side_chat.messages.order(:id).pluck(:content)
  end

  test "side chats stay out of the chat lists, search and recall, and go with their main chat" do
    side_chat = @chat.start_side_chat("What are the budget lines?", model: ChatModel.default_for(@amy))
    other = @amy.chats.start("Another task", model: ChatModel.default_for(@amy))

    assert_not_includes @amy.chats.conversations, side_chat
    assert_not_includes Chat.search("budget", by: @amy).map(&:chat), side_chat
    assert_not_includes other.recallable_chats, side_chat

    @chat.destroy!
    assert_not Chat.exists?(side_chat.id)
  end
end
