require "test_helper"

class PhoneTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper, WhatsappTestHelper

  test "a link code links the number that sends it, once and only in time" do
    phone = users(:amy_acme).create_phone!
    phone.start_linking
    assert phone.linking?
    assert_equal 10, phone.link_code.length

    travel Phone::LINK_CODE_EXPIRATION + 1.second do
      assert_nil Phone.link(phone.link_code, "15550101234")
    end

    assert_equal phone, Phone.link(phone.link_code, "15550101234")
    assert_equal "15550101234", phone.reload.number
    assert_nil phone.link_code
    assert_equal "+15550101234", phone.display_number
  end

  test "a number moves to the account that links it last" do
    linked_phone users(:amy_acme)
    phone = users(:zoe_globex).create_phone!.tap(&:start_linking)

    Phone.link(phone.link_code, "15550101234")

    assert_nil users(:amy_acme).reload.phone
    assert_equal "15550101234", users(:zoe_globex).reload.phone.number
  end

  test "a question starts a chat that later messages go on with until a long pause" do
    phone = linked_phone

    assert_enqueued_with job: Chat::ResponseJob do
      phone.ask "How many quotes are open today?"
    end
    chat = phone.whatsapp_conversations.sole.chat
    assert_equal users(:amy_acme), chat.creator
    assert chat.responding?
    assert_includes Chat.conversations, chat

    respond(chat)
    phone.ask "And yesterday?"
    assert_equal 2, chat.messages.where(role: "user").count

    respond(chat)
    travel Phone::CONVERSATION_GAP + 1.minute do
      phone.ask "Something else"
      assert_equal 2, phone.whatsapp_conversations.count
    end
  end

  test "“new” starts over" do
    phone = linked_phone
    phone.ask "First topic"
    respond(phone.whatsapp_conversations.sole.chat)

    phone.ask " New "
    assert_empty phone.whatsapp_conversations
    assert_equal [ "Okay, your next message starts a new chat." ], whatsapp_texts

    phone.ask "Second topic"
    assert_equal "Second topic", phone.whatsapp_conversations.sole.chat.title
  end

  test "a message while a run holds the chat waits in the queue with its files, and is answered after" do
    phone = linked_phone
    phone.ask "First question"
    chat = phone.whatsapp_conversations.sole.chat
    blob = ActiveStorage::Blob.create_and_upload!(io: file_fixture("invoice.pdf").open, filename: "invoice.pdf")

    hold(chat)
    phone.ask "Second question", files: [ blob ]
    assert_empty whatsapp_texts
    assert_equal [ "invoice.pdf" ], chat.queued_messages.sole.attachments.map { it.filename.to_s }

    release(chat)
    stub_replies "The answer to both questions."
    respond(chat)
    perform_enqueued_jobs only: WhatsappConversation::ReplyJob

    assert_equal [ "First question", "Second question" ], chat.messages.questions.order(:id).pluck(:content)
    assert_equal blob, chat.messages.questions.order(:id).last.attachments.sole.blob
    assert_equal [ "The answer to both questions." ], whatsapp_texts
  end

  test "nothing is sent once WhatsApp's 24-hour window has closed" do
    phone = linked_phone
    travel Phone::REPLY_WINDOW + 1.minute do
      phone.say "A late answer"
    end
    assert_empty whatsapp_texts
  end

  test "a person removed from the account loses their number" do
    linked_phone users(:mike_acme)
    users(:mike_acme).deactivate
    assert_not Phone.exists?(number: "15550101234")
  end
end
