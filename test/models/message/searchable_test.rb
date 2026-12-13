require "test_helper"

class Message::SearchableTest < ActiveSupport::TestCase
  setup do
    @amy = users(:amy_acme)
    @chat = @amy.chats.start("What is the refund policy?", model: ChatModel.default_for(@amy))
    @chat.messages.create!(role: "assistant", content: "Products can be returned within 14 days.")
  end

  test "finds a chat by a word in a question or an answer, whatever its case" do
    assert_equal [ @chat ], Chat.search("POLICY", by: @amy).map(&:chat)
    assert_equal "Products can be returned within 14 days.", Chat.search("returned", by: @amy).sole.message.content
  end

  test "finds a question that came with files" do
    chat = @amy.chats.start("What’s the amount on the invoice?", model: ChatModel.default_for(@amy), files: [ Rack::Test::UploadedFile.new(file_fixture("invoice.pdf")) ])

    chat.update!(title: "Invoice")

    assert_equal "What’s the amount on the invoice?", Chat.search("amount", by: @amy).sole.message&.content
  end

  test "lists each chat once, even when several messages match" do
    assert_equal 1, Chat.search("refund returned", by: @amy).size
  end

  test "finds a renamed chat by its title" do
    @chat.update!(title: "After-sales rules")

    assert_equal [ @chat ], Chat.search("after-sales", by: @amy).map(&:chat)
    assert_nil Chat.search("after-sales", by: @amy).sole.message
  end

  test "sees only chats the person may open" do
    assert_empty Chat.search("refund", by: users(:mike_acme))

    @chat.move_to(projects(:budget))
    assert_equal [ @chat ], Chat.search("refund", by: users(:mike_acme)).map(&:chat)
    assert_empty Chat.search("refund", by: users(:zoe_globex))
  end

  test "a deleted chat leaves the index" do
    @chat.destroy

    assert_empty Chat.search("refund", by: @amy)
  end

  test "words under three letters and empty queries find nothing" do
    assert_empty Chat.search("is", by: @amy)
    assert_empty Chat.search("", by: @amy)
  end
end
