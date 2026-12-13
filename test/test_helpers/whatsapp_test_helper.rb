module WhatsappTestHelper
  SETTINGS = { "WHATSAPP_ACCESS_TOKEN" => "wa-token", "WHATSAPP_PHONE_NUMBER_ID" => "1001", "WHATSAPP_APP_SECRET" => "app-secret",
               "WHATSAPP_VERIFY_TOKEN" => "verify-me", "WHATSAPP_BUSINESS_NUMBER" => "+1 555 010 0000" }
  MESSAGES_URL = "#{Whatsapp::URL}1001/messages"

  extend ActiveSupport::Concern

  included do
    setup do
      stub_env SETTINGS
      @whatsapp_sent = []
      @stubs.post(MESSAGES_URL) { |env| @whatsapp_sent << JSON.parse(env.body); [ 200, {}, '{"messages":[{"id":"wamid.out"}]}' ] }
    end
  end

  def whatsapp_texts
    @whatsapp_sent.filter_map { it.dig("text", "body") }
  end

  def whatsapp_message(from:, text: nil, id: "wamid.#{SecureRandom.hex(4)}", **data)
    { "from" => from, "id" => id, "timestamp" => Time.current.to_i.to_s, "type" => text ? "text" : data.keys.first.to_s,
      **({ "text" => { "body" => text } } if text).to_h, **data.deep_stringify_keys }
  end

  def linked_phone(user = users(:amy_acme), number: "15550101234")
    user.create_phone!(number: number, last_message_at: Time.current)
  end
end
