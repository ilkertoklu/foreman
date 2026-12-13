require "test_helper"

class Chat::RevisingTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @amy = users(:amy_acme)
    @chat = @amy.chats.start("How long is the refund window?", model: ChatModel.default_for(@amy))
    stub_replies "14 days."
    respond(@chat)
  end

  test "answering again drops the answer and asks its question again" do
    assert_enqueued_with job: Chat::ResponseJob do
      assert @chat.ask_again(@chat.messages.answers.sole)
    end

    assert_equal [ "user" ], @chat.reload.messages.pluck(:role)
    assert @chat.responding?

    stub_replies "Fourteen days."
    respond(@chat)
    assert_equal "Fourteen days.", @chat.reload.messages.last.content
  end

  test "answering again with another model switches the chat to it" do
    with_chat_models [ { id: "fake-model", provider: "fake", name: "Fake" }, { id: "fake-unpriced", provider: "fake", name: "Fake 2" } ] do
      @chat.ask_again(@chat.messages.answers.sole, model: ChatModel.for("fake-unpriced", "fake"))
    end

    assert_equal "fake-unpriced", @chat.reload.model.model_id
    assert_equal [ "user" ], @chat.messages.pluck(:role)
  end

  test "asking a failed answer again goes on from where it stopped, keeping what its tools already did" do
    stub_replies tool_call(:remember, content: "Finance manager."), RubyLLM::ServerError.new("boom")
    @chat.post("Remember my role")
    respond(@chat)
    assert @chat.failed?
    remembered = @chat.tool_calls.sole

    stub_replies "Remembered."
    assert @chat.ask_again(@chat.messages.questions.last)
    respond(@chat)

    assert_equal remembered, @chat.tool_calls.sole
    assert_equal [ "Finance manager." ], @amy.memories.pluck(:content)
    assert_equal %w[ user assistant tool assistant ], @chat.messages.where(id: @chat.messages.questions.last.id..).order(:id).pluck(:role)
    assert_equal "Remembered.", @chat.messages.last.content
  end

  test "asking a question again keeps it and its files and drops everything after it" do
    question = @chat.messages.first
    question.attachments.attach(io: StringIO.new("a,b\n1,2"), filename: "sales.csv", content_type: "text/csv")
    @chat.post("What about damaged products?")
    stub_replies "30 days."
    respond(@chat)

    assert @chat.ask_again(question)

    @chat.reload
    assert_equal [ question ], @chat.messages.to_a
    assert_equal [ "sales.csv" ], question.attachments.map { it.filename.to_s }
  end

  test "asking again from an older answer asks the question before it" do
    first_answer = @chat.messages.answers.sole
    @chat.post("What about damaged products?")
    stub_replies "30 days."
    respond(@chat)

    assert @chat.ask_again(first_answer)

    assert_equal [ "How long is the refund window?" ], @chat.reload.messages.pluck(:content)
    assert @chat.responding?
  end

  test "nothing is revised while an answer runs" do
    hold(@chat)

    assert_not @chat.ask_again(@chat.messages.first)
    assert_equal 2, @chat.reload.messages.count
  end
end
