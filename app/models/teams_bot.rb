module TeamsBot
  class Error < StandardError; end

  OPENID_CONFIGURATION = "https://login.botframework.com/v1/.well-known/openidconfiguration"
  ISSUER = "https://api.botframework.com"
  SCOPE = "https://api.botframework.com/.default"
  CLOCK_SKEW = 5.minutes
  TIMEOUT = 10.seconds

  mattr_accessor :token, :token_expires_at

  extend self

  def available?
    Integration.find(:microsoft).oauth_ready?
  end

  def authentic?(authorization, service_url:)
    header, payload, signature = authorization.to_s.delete_prefix("Bearer ").split(".", 3)
    key = signing_keys[JSON.parse(decode(header))["kid"]] or return false
    claims = JSON.parse(decode(payload))

    key.verify("SHA256", decode(signature), "#{header}.#{payload}") &&
      claims["iss"] == ISSUER && claims["aud"] == app_id && service_url.present? &&
      (claims["serviceurl"] || claims["serviceUrl"]) == service_url &&
      Time.at(claims["exp"].to_i).after?(CLOCK_SKEW.ago) && Time.at(claims["nbf"].to_i).before?(CLOCK_SKEW.from_now)
  rescue ArgumentError, JSON::ParserError, OpenSSL::OpenSSLError, Error
    false
  end

  def receive(activity)
    return unless activity.first_delivery?

    if activity.personal?
      TeamsConversation.receive(activity)
    elsif activity.message?
      TeamsPlace.receive(activity)
    end
  end

  def deliver(service_url, conversation_id, activity)
    response = http(service_url).post("v3/conversations/#{ERB::Util.url_encode(conversation_id)}/activities", activity.to_json,
      "Authorization" => "Bearer #{access_token}", "Content-Type" => "application/json")
    raise Error, "The Teams message couldn’t be sent (#{response.status})" unless response.success?
  rescue Faraday::Error => error
    raise Error, error.message
  end

  def tenant_of(member_id, service_url:, conversation_id:)
    response = http(service_url).get("v3/conversations/#{ERB::Util.url_encode(conversation_id)}/members/#{ERB::Util.url_encode(member_id)}", nil,
      "Authorization" => "Bearer #{access_token}")
    raise Error, "Teams didn’t say who the person is (#{response.status})" unless response.success?

    JSON.parse(response.body)["tenantId"]
  rescue Faraday::Error, JSON::ParserError => error
    raise Error, error.message
  end

  private
    def app_id
      Integration.find(:microsoft).client_credentials[:client_id]
    end

    def signing_keys
      Rails.cache.fetch("teams_bot/signing_keys", expires_in: 1.hour) do
        jwks_uri = get(OPENID_CONFIGURATION).fetch("jwks_uri")
        get(jwks_uri).fetch("keys").select { Array(it["endorsements"]).include?("msteams") }.to_h { [ it["kid"], it["x5c"].first ] }
      end.transform_values { OpenSSL::X509::Certificate.new(Base64.decode64(it)).public_key }
    end

    def get(url)
      JSON.parse(Integration::Microsoft.http(url).get.body)
    rescue Faraday::Error, JSON::ParserError, KeyError => error
      raise Error, error.message
    end

    def access_token
      if token.nil? || token_expires_at.before?(1.minute.from_now)
        credentials = Integration.find(:microsoft).client_credentials
        params = { grant_type: "client_credentials", client_id: credentials[:client_id], client_secret: credentials[:client_secret], scope: SCOPE }
        body = JSON.parse(Integration::Microsoft.http("https://login.microsoftonline.com/").post("#{tenant}/oauth2/v2.0/token", params.to_query).body)
        self.token, self.token_expires_at = body.fetch("access_token"), body.fetch("expires_in").to_i.seconds.from_now
      end
      token
    rescue JSON::ParserError, KeyError
      raise Error, "Couldn’t get a token for the Teams bot"
    end

    def tenant
      ENV["MICROSOFT_BOT_TENANT_ID"].presence || Rails.application.credentials.microsoft_bot_tenant_id.presence || "botframework.com"
    end

    def http(service_url)
      raise Error, "The Teams service address isn’t secure" unless service_url.to_s.start_with?("https://")
      Upstream.http(service_url.end_with?("/") ? service_url : "#{service_url}/", timeout: TIMEOUT)
    end

    def decode(part)
      Base64.urlsafe_decode64(part.to_s)
    end
end
