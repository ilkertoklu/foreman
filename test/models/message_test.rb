require "test_helper"

class MessageTest < ActiveSupport::TestCase
  test "an answer's excerpt is its plain words, cut at a word with an ellipsis" do
    user = users(:mike_acme)
    chat = user.chats.start("Hello", model: ChatModel.default_for(user))
    stub_replies "## Summary\n\n**Sales** _grew_. #{"Here are the details " * 20}"
    respond(chat)

    excerpt = chat.messages.answers.last.excerpt_for(user)

    assert excerpt.start_with?("Summary Sales grew. Here are the details")
    assert excerpt.end_with?("…")
    assert_operator excerpt.length, :<=, Message::EXCERPT_LENGTH
  end
end
