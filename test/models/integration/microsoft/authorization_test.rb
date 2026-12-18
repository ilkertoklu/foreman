require "test_helper"

class Integration::Microsoft::AuthorizationTest < ActiveSupport::TestCase
  GRAPH = "https://graph.microsoft.com/v1.0/"
  TOKEN = "https://login.microsoftonline.com/organizations/oauth2/v2.0/token"

  setup do
    stub_oauth_apps :microsoft
    @connection = users(:amy_acme).connections.create!(integration_key: "microsoft")
  end

  test "signs in with the code flow and PKCE, then stores the tokens" do
    url = URI(@connection.authorization_url(redirect_uri: "https://foreman.test/connections/callback"))
    query = Rack::Utils.parse_query(url.query)

    assert_equal "login.microsoftonline.com", url.host
    assert_equal "app-id", query["client_id"]
    assert_equal "S256", query["code_challenge_method"]
    assert_includes query["scope"].split, "offline_access"
    assert_nil query["resource"]

    @stubs.post(TOKEN) do |env|
      form = Rack::Utils.parse_query(env.body)
      assert_equal %w[ authorization_code good app-secret ], form.values_at("grant_type", "code", "client_secret")
      assert_equal query["code_challenge"], Base64.urlsafe_encode64(Digest::SHA256.digest(form["code_verifier"]), padding: false)
      token_response("first", refresh: "refresh")
    end
    @stubs.get("#{GRAPH}me") do |env|
      assert_equal "mail,userPrincipalName", env.params["$select"]
      json(mail: nil, userPrincipalName: "amy@acme.onmicrosoft.com")
    end

    @connection.authorize("code" => "good", "state" => query["state"])

    assert @connection.connected?
    assert_equal "first", Connection.find(@connection.id).authorization.access_token
    assert_not RubyLLM::ActiveRecord::MCPCredential.exists?(owner: @connection), "Graph tokens stay off the MCP credential table"
    assert_not_includes Connection.connection.select_value("SELECT microsoft_credentials FROM connections WHERE id = #{@connection.id}"), "refresh"
    assert_equal "amy@acme.onmicrosoft.com", @connection.reload.signed_in_as
  end

  test "refuses a callback whose state doesn't match" do
    @connection.authorization_url(redirect_uri: "https://foreman.test/connections/callback")

    error = assert_raises(Integration::Microsoft::Error) { @connection.authorize("code" => "good", "state" => "other") }
    assert_match "didn’t match", error.message
    assert @connection.pending?
  end

  test "refuses a callback after ten minutes, or one replayed after signing in" do
    state = Rack::Utils.parse_query(URI(@connection.authorization_url(redirect_uri: "https://foreman.test/cb")).query)["state"]

    travel 11.minutes do
      assert_match "expired", assert_raises(Integration::Microsoft::Error) { @connection.authorize("code" => "c", "state" => state) }.message
    end

    @stubs.post(TOKEN) { token_response("first", refresh: "refresh") }
    @stubs.get("#{GRAPH}me") { json(mail: "amy@acme.example") }
    @connection.authorize("code" => "c", "state" => state)
    assert_match "hasn’t started", assert_raises(Integration::Microsoft::Error) { @connection.authorize("code" => "c", "state" => state) }.message
  end

  test "renews an expiring token with the refresh token" do
    authorize_microsoft @connection, expires_in: 30.seconds

    @stubs.post(TOKEN) do |env|
      assert_equal %w[ refresh_token refresh ], Rack::Utils.parse_query(env.body).values_at("grant_type", "refresh_token")
      token_response("second")
    end

    assert_equal "second", Connection.find(@connection.id).authorization.access_token
  end

  private
    def token_response(access, refresh: nil)
      json({ access_token: access, refresh_token: refresh, expires_in: 3600, token_type: "Bearer" }.compact)
    end

    def json(body)
      [ 200, { "Content-Type" => "application/json" }, body.to_json ]
    end
end
