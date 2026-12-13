require "test_helper"

class WhatsappConversationTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper, WhatsappTestHelper

  setup do
    @phone = linked_phone
    @phone.ask "Summarize the quotes"
    @chat = @phone.whatsapp_conversations.sole.chat
  end

  test "a finished answer goes back to WhatsApp in its own marks" do
    stub_replies "**3 quotes** are open."

    assert_enqueued_with job: WhatsappConversation::ReplyJob do
      respond(@chat)
    end
    perform_enqueued_jobs only: WhatsappConversation::ReplyJob

    assert_equal [ "*3 quotes* are open." ], whatsapp_texts
    assert_equal "15550101234", @whatsapp_sent.last["to"]
  end

  test "a cut answer or one that made files ends with the chat's address" do
    stub_replies(([ "a" * 4000 ] * 4).join("\n\n"))
    respond(@chat)
    @chat.whatsapp_conversation.reply

    assert_equal 3, whatsapp_texts.size
    assert whatsapp_texts.last.end_with?("Files and the full chat: #{@chat.url}")

    @whatsapp_sent.clear
    @phone.ask "Put it in a spreadsheet"
    stub_replies run_code("import openpyxl\nopenpyxl.Workbook().save('Quotes.xlsx')"), "Done."
    respond(@chat.reload)
    @chat.whatsapp_conversation.reply
    assert_equal [ "Done.\n\nFiles and the full chat: #{@chat.url}" ], whatsapp_texts
  end

  test "a long answer that WhatsApp refused halfway goes on from the part it stopped at" do
    stub_replies [ "a" * 4000, "b" * 4000, "c" * 4000 ].join("\n\n")
    respond(@chat)
    @stubs.post(MESSAGES_URL) { [ 500, {}, "{}" ] }

    perform_enqueued_jobs only: WhatsappConversation::ReplyJob
    assert_equal %w[ a ], whatsapp_texts.map(&:first)

    perform_enqueued_jobs only: WhatsappConversation::ReplyJob
    assert_equal %w[ a b c ], whatsapp_texts.map(&:first)
  end

  test "an answer tried again in Foreman after it failed sends the new answer, not the one before" do
    stub_replies "3 quotes are open."
    respond(@chat)
    @phone.ask "Which one is highest?"
    stub_replies RuntimeError.new("The provider didn’t answer")
    assert_raises(RuntimeError) { respond(@chat.reload) }
    @whatsapp_sent.clear

    stub_replies "Northwind’s quote is the highest."
    clear_enqueued_jobs
    Chat.find(@chat.id).respond_later
    perform_enqueued_jobs only: Chat::ResponseJob
    perform_enqueued_jobs only: WhatsappConversation::ReplyJob

    assert_equal [ "Northwind’s quote is the highest." ], whatsapp_texts
  end

  test "an answer cut off by a crash goes back once it goes on, and only once" do
    crash_while_holding(@chat)
    clear_enqueued_jobs
    stub_replies "3 quotes are open."

    ResumeInterruptedChatsJob.perform_now
    perform_enqueued_jobs only: Chat::ResponseJob
    Chat::ResponseJob.perform_now(@chat)
    perform_enqueued_jobs only: WhatsappConversation::ReplyJob

    assert_equal [ "3 quotes are open." ], whatsapp_texts
  end

  test "a waiting question is asked with its options and a link to its card" do
    stub_replies tool_call(:ask_person, question: "Which quote?", options: [ { label: "A", then: "" }, { label: "B", then: "" } ], recommended: 0, reason: "It’s the cheapest."),
      "OK."
    respond(@chat)
    @chat.whatsapp_conversation.reply

    tool_call = @chat.undecided_tool_calls.sole
    assert_equal "I have a question before I go on:\nWhich quote?\n1. A (recommended)\n2. B\nTo answer: #{@chat.url}##{ActionView::RecordIdentifier.dom_id(tool_call)}", whatsapp_texts.last
  end

  test "a message written while the answer runs joins it, and the reply carries both answers" do
    stub_replies "3 quotes are open.", "Atlas Grocers has the biggest one."
    while_answering { @phone.ask "Which one is biggest?" }

    respond(@chat)
    perform_enqueued_jobs only: WhatsappConversation::ReplyJob

    assert_equal [ "Summarize the quotes", "Which one is biggest?" ], @chat.messages.questions.order(:id).pluck(:content)
    assert_equal [ "3 quotes are open.\n\nAtlas Grocers has the biggest one." ], whatsapp_texts
  end

  test "a failure, or a change waiting for approval, is told; a stopped answer isn't" do
    stub_replies RubyLLM::RateLimitError.new("slow down")
    respond(@chat)
    @chat.whatsapp_conversation.reply
    assert_equal [ Chat::Responding::FAILURE_MESSAGES[RubyLLM::RateLimitError] ], whatsapp_texts

    @chat.update! status: :waiting_for_approval
    @chat.whatsapp_conversation.reply
    assert_equal "I need your approval before I go on: #{@chat.url}", whatsapp_texts.last

    @chat.update! status: :idle
    assert_no_difference -> { whatsapp_texts.size } do
      @chat.whatsapp_conversation.reply
    end
  end

  test "an answer waiting for a service to be connected says which, with the chat's address" do
    stub_replies tool_call(:connect_service, service: "atlassian"), "OK."
    respond(@chat)
    @chat.whatsapp_conversation.reply

    assert_equal "I need #{Integration.find(:atlassian).name} connected to go on. Connect it in Foreman: #{@chat.url}", whatsapp_texts.last
  end

  test "chats started in Foreman answer only there" do
    chat = users(:amy_acme).chats.start("Hello", model: ChatModel.default_for(users(:amy_acme)))
    assert_no_enqueued_jobs only: WhatsappConversation::ReplyJob do
      respond(chat)
    end
  end
end
