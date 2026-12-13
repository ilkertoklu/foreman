require "test_helper"

class TeamsBotTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper, TeamsBotTestHelper

  SERVICE_URL = TeamsBotTestHelper::SERVICE_URL

  test "a token Microsoft signed for this bot and this service is authentic" do
    assert TeamsBot.authentic?("Bearer #{bot_framework_token}", service_url: SERVICE_URL)
  end

  test "a token for another bot, another service, from another issuer or out of date is not" do
    assert_not TeamsBot.authentic?("Bearer #{bot_framework_token(aud: "other-app")}", service_url: SERVICE_URL)
    assert_not TeamsBot.authentic?("Bearer #{bot_framework_token}", service_url: "https://attacker.example/")
    assert_not TeamsBot.authentic?("Bearer #{bot_framework_token(iss: "https://attacker.example")}", service_url: SERVICE_URL)
    assert_not TeamsBot.authentic?("Bearer #{bot_framework_token(exp: 10.minutes.ago.to_i)}", service_url: SERVICE_URL)
    assert_not TeamsBot.authentic?("Bearer #{bot_framework_token(nbf: 10.minutes.from_now.to_i)}", service_url: SERVICE_URL)
  end

  test "a token signed by anyone else, or no token, is not" do
    header, payload, _ = bot_framework_token.split(".")
    forged = Base64.urlsafe_encode64(OpenSSL::PKey::RSA.new(2048).sign("SHA256", "#{header}.#{payload}"), padding: false)

    assert_not TeamsBot.authentic?("Bearer #{header}.#{payload}.#{forged}", service_url: SERVICE_URL)
    assert_not TeamsBot.authentic?(nil, service_url: SERVICE_URL)
    assert_not TeamsBot.authentic?("Bearer nonsense", service_url: SERVICE_URL)
  end

  test "a key Microsoft doesn't endorse for Teams signs nothing" do
    stub_upstream_calls
    @stubs.get(TeamsBot::OPENID_CONFIGURATION) { json_response jwks_uri: "https://login.botframework.com/v1/.well-known/keys" }
    @stubs.get("https://login.botframework.com/v1/.well-known/keys") do
      json_response keys: [ { kid: "key-1", x5c: [ Base64.strict_encode64(CERTIFICATE.to_der) ], endorsements: %w[ webchat ] } ]
    end

    assert_not TeamsBot.authentic?("Bearer #{bot_framework_token}", service_url: SERVICE_URL)
  end

  test "an activity Teams delivers again is answered once" do
    stub_replies "There are three open tickets."
    activity = TeamsBot::Activity.new(teams_activity("What are the open tickets?"))

    perform_enqueued_jobs { 2.times { TeamsBot.receive activity } }

    assert_equal 1, users(:amy_acme).chats.sole.messages.where(role: "user").count
    assert_equal 1, teams_texts.count
  end

  test "messages go out with one token while it lasts" do
    2.times { TeamsBot.deliver SERVICE_URL, "a:1;messageid=2", type: "typing" }

    assert_equal [ "a:1;messageid=2" ] * 2, @teams_messages.map { it["conversation"] }
    assert_equal "bot-token", TeamsBot.token
  end

  test "a service address that isn't https gets nothing" do
    assert_raises(TeamsBot::Error) { TeamsBot.deliver "http://smba.trafficmanager.net/emea/", "a:1", type: "typing" }
    assert_empty @teams_messages
  end
end
