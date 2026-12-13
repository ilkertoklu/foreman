require "test_helper"

class Whatsapp::MessageTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper, WhatsappTestHelper

  test "picks the messages out of a webhook delivery, leaving status updates" do
    payload = { "entry" => [ { "changes" => [
      { "field" => "messages", "value" => { "messages" => [ { "id" => "a" }, { "id" => "b" } ] } },
      { "field" => "messages", "value" => { "statuses" => [ { "id" => "c" } ] } }
    ] } ] }

    assert_equal %w[ a b ], Whatsapp::Message.all_in(payload).pluck("id")
  end

  test "a text from a linked number is asked in its person's chat, shown as read and typing" do
    linked_phone

    Whatsapp::Message.new(whatsapp_message(from: "15550101234", text: "Hello", id: "wamid.1")).receive

    assert_equal "Hello", users(:amy_acme).chats.sole.messages.sole.content
    assert_equal({ "messaging_product" => "whatsapp", "status" => "read", "message_id" => "wamid.1", "typing_indicator" => { "type" => "text" } }, @whatsapp_sent.sole)
  end

  test "the same message delivered twice is asked once" do
    linked_phone
    message = whatsapp_message(from: "15550101234", text: "Hello")

    2.times { Whatsapp::Message.new(message).receive }

    assert_equal 1, Message.where(content: "Hello").count
  end

  test "a message from an unlinked number is logged and left unanswered" do
    log = StringIO.new
    Rails.logger.broadcast_to(ActiveSupport::Logger.new(log))

    assert_no_difference -> { Chat.count } do
      Whatsapp::Message.new(whatsapp_message(from: "15550109876", text: "Hi")).receive
    end

    assert_empty @whatsapp_sent
    assert_match "unlinked number ending 9876", log.string
    assert_no_match "15550109876", log.string
  ensure
    Rails.logger.stop_broadcasting_to(Rails.logger.broadcasts.last)
  end

  test "a link code links the number and says so" do
    phone = users(:amy_acme).create_phone!.tap(&:start_linking)

    assert_no_difference -> { Chat.count } do
      Whatsapp::Message.new(whatsapp_message(from: "15550101234", text: phone.link_message)).receive
    end

    assert_equal "15550101234", phone.reload.number
    assert_match "linked to your Acme account", whatsapp_texts.sole
  end

  test "a document arrives as a file of the question, with its caption as the text" do
    linked_phone
    stub_media "media-1", file_fixture("invoice.pdf").binread, "application/pdf"

    Whatsapp::Message.new(whatsapp_message(from: "15550101234", document: { id: "media-1", filename: "invoice.pdf", caption: "What’s the total?" })).receive

    question = users(:amy_acme).chats.sole.messages.sole
    assert_equal "What’s the total?", question.content
    assert_equal [ "invoice.pdf" ], question.attachments.map { it.filename.to_s }
  end

  test "a photo without a caption is named and asked about" do
    linked_phone
    stub_media "media-2", "\x89PNG\r\n\x1A\n".b + "0" * 32, "image/png"

    Whatsapp::Message.new(whatsapp_message(from: "15550101234", image: { id: "media-2" })).receive

    question = users(:amy_acme).chats.sole.messages.sole
    assert_equal "Look at the attached file.", question.content
    assert_equal "whatsapp-image.png", question.attachments.sole.filename.to_s
  end

  test "a file of a kind Foreman can't read, or one that can't be fetched, is explained instead" do
    linked_phone
    stub_media "media-3", "OggS voice", "audio/ogg"

    assert_no_difference -> { Chat.count } do
      Whatsapp::Message.new(whatsapp_message(from: "15550101234", audio: { id: "media-3" })).receive
    end
    assert_match Upload::UNSUPPORTED, whatsapp_texts.last
    assert_equal 0, ActiveStorage::Blob.count

    @stubs.get("#{Whatsapp::URL}media-4") { [ 404, {}, '{"error":{"message":"Not found"}}' ] }
    Whatsapp::Message.new(whatsapp_message(from: "15550101234", document: { id: "media-4" })).receive
    assert_equal "I couldn’t get the file: Not found. Try sending it again.", whatsapp_texts.last
  end

  test "a location or a contact card is declined, even after a day of silence" do
    linked_phone.update! last_message_at: 2.days.ago
    Whatsapp::Message.new(whatsapp_message(from: "15550101234", location: { latitude: 40.7, longitude: -74 })).receive
    assert_match "can’t read this kind of message", whatsapp_texts.sole
  end

  private
    def stub_media(id, content, mime_type)
      url = "https://lookaside.fbsbx.com/whatsapp_business/attachments/?mid=#{id}"
      @stubs.get("#{Whatsapp::URL}#{id}") { [ 200, {}, { url: url, mime_type: mime_type, file_size: content.bytesize }.to_json ] }
      @stubs.get(url) { |env| assert_equal "Bearer wa-token", env.request_headers["Authorization"]; [ 200, {}, content ] }
    end
end
