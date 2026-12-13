module Whatsapp
  class Error < StandardError; end

  URL = "https://graph.facebook.com/v23.0/"
  TIMEOUT = 15.seconds
  SETTINGS = %i[ whatsapp_access_token whatsapp_phone_number_id whatsapp_app_secret whatsapp_verify_token whatsapp_business_number ]

  extend self

  def configured?
    SETTINGS.all? { setting(it).present? }
  end

  def setting(name)
    ENV[name.to_s.upcase].presence || Rails.application.credentials.dig(name)
  end

  def chat_url(text)
    "https://wa.me/#{setting(:whatsapp_business_number).to_s.delete("^0-9")}?text=#{ERB::Util.url_encode(text)}"
  end

  def send_text(to, text)
    post "messages", messaging_product: "whatsapp", recipient_type: "individual", to: to, type: "text", text: { body: text, preview_url: false }
  end

  def mark_read(message_id)
    post "messages", messaging_product: "whatsapp", status: "read", message_id: message_id, typing_indicator: { type: "text" }
  end

  def download(media_id, limit:)
    media = request(:get, media_id)
    raise Error, "the file is too big" if media["file_size"].to_i > limit

    response = http(media["url"]).get(media["url"], nil, authorization)
    raise Error, "the file couldn’t be downloaded (#{response.status})" unless response.success?
    raise Error, "the file is too big" if response.body.bytesize > limit

    [ response.body, media["mime_type"] ]
  rescue Faraday::Error
    raise Error, "the file couldn’t be downloaded"
  end

  def signed?(body, signature)
    expected = "sha256=#{OpenSSL::HMAC.hexdigest("SHA256", setting(:whatsapp_app_secret).to_s, body)}"
    ActiveSupport::SecurityUtils.secure_compare(expected, signature.to_s)
  end

  def verify_token?(token)
    ActiveSupport::SecurityUtils.secure_compare(setting(:whatsapp_verify_token).to_s, token.to_s)
  end

  private
    def post(path, body)
      request :post, "#{setting(:whatsapp_phone_number_id)}/#{path}", body.to_json
    end

    def request(method, path, body = nil)
      response = http(URL).run_request(method, path, body, authorization.merge("Content-Type" => "application/json"))
      json = response.body.present? ? JSON.parse(response.body) : {}
      response.success? ? json : raise(Error, json.dig("error", "message") || "WhatsApp request failed (#{response.status})")
    rescue Faraday::Error, JSON::ParserError
      raise Error, "WhatsApp couldn’t be reached"
    end

    def authorization
      { "Authorization" => "Bearer #{setting(:whatsapp_access_token)}" }
    end

    def http(url)
      Upstream.http(url, timeout: TIMEOUT)
    end
end
