module TeamsBotTestHelper
  extend ActiveSupport::Concern

  SERVICE_URL = "https://smba.trafficmanager.net/emea/"
  SIGNING_KEY = OpenSSL::PKey::RSA.new(2048)
  CERTIFICATE = OpenSSL::X509::Certificate.new.tap do |certificate|
    certificate.version, certificate.serial = 2, 1
    certificate.subject = certificate.issuer = OpenSSL::X509::Name.parse("/CN=botframework")
    certificate.public_key = SIGNING_KEY.public_key
    certificate.not_before, certificate.not_after = 1.day.ago, 1.year.from_now
    certificate.sign SIGNING_KEY, OpenSSL::Digest::SHA256.new
  end

  included do
    setup do
      stub_oauth_apps :microsoft
      TeamsBot.token = nil
      @teams_messages = []

      @stubs.get(TeamsBot::OPENID_CONFIGURATION) { json_response jwks_uri: "https://login.botframework.com/v1/.well-known/keys" }
      @stubs.get("https://login.botframework.com/v1/.well-known/keys") do
        json_response keys: [ { kid: "key-1", x5c: [ Base64.strict_encode64(CERTIFICATE.to_der) ], endorsements: %w[ msteams ] } ]
      end
      @stubs.post("https://login.microsoftonline.com/botframework.com/oauth2/v2.0/token") do |env|
        assert_equal %w[ client_credentials app-id app-secret ], Rack::Utils.parse_query(env.body).values_at("grant_type", "client_id", "client_secret")
        json_response access_token: "bot-token", expires_in: 3600
      end
      @stubs.post(%r{\A/emea/v3/conversations/[^/]+/activities\z}) do |env|
        assert_equal "Bearer bot-token", env.request_headers["Authorization"]
        @teams_messages << JSON.parse(env.body).merge("conversation" => CGI.unescape(env.url.path.split("/")[-2]))
        json_response id: "reply"
      end
    end
  end

  private
    def bot_framework_token(**claims)
      claims = { iss: TeamsBot::ISSUER, aud: "app-id", serviceurl: SERVICE_URL, nbf: 1.minute.ago.to_i, exp: 1.hour.from_now.to_i }.merge(claims)
      header, payload = [ { alg: "RS256", kid: "key-1" }, claims ].map { Base64.urlsafe_encode64(it.to_json, padding: false) }
      "#{header}.#{payload}.#{Base64.urlsafe_encode64(SIGNING_KEY.sign("SHA256", "#{header}.#{payload}"), padding: false)}"
    end

    def teams_activity(text, from: "oid-amy", conversation: "personal-amy", id: "activity-1", **extra)
      { "type" => "message", "id" => id, "serviceUrl" => SERVICE_URL, "text" => text,
        "from" => { "id" => "29:amy", "aadObjectId" => from }, "recipient" => { "id" => "28:foreman", "name" => "Foreman" },
        "conversation" => { "id" => conversation, "tenantId" => "tenant-acme", "conversationType" => "personal" } }.merge(extra.deep_stringify_keys)
    end

    def mention(text, conversation: "19:general@thread.tacv2;messageid=1", **extra)
      teams_activity("<at>Foreman</at> #{text}", conversation: conversation, from: nil,
        entities: [ { type: "mention", text: "<at>Foreman</at>", mentioned: { id: "28:foreman" } } ],
        channelData: { channel: { id: conversation.split(";").first } }, **extra).deep_merge(
        "conversation" => { "conversationType" => "channel" }, "from" => extra[:from]&.deep_stringify_keys || { "id" => "29:alex", "name" => "Alex Carter" })
    end

    def teams_texts
      @teams_messages.select { it["type"] == "message" }.map { it["text"] }
    end

    def json_response(body)
      [ 200, { "Content-Type" => "application/json" }, body.to_json ]
    end
end
