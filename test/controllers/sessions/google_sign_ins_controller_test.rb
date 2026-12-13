require "test_helper"

class Sessions::GoogleSignInsControllerTest < ActionDispatch::IntegrationTest
  setup do
    stub_oauth_apps :google
  end

  test "the sign-in page offers Google only when the Google client is set up" do
    get new_session_path
    assert_select "form[action=?]", session_google_sign_in_path, text: "Sign in with Google"

    stub_env "GOOGLE_CLIENT_SECRET" => nil
    get new_session_path
    assert_select "form[action=?]", session_google_sign_in_path, count: 0
    post session_google_sign_in_path
    assert_redirected_to new_session_path
  end

  test "a known address signs straight in" do
    state = start_sign_in
    expect_google_to_identify "AMY@acme.example"

    assert_no_difference -> { Identity.count } do
      get session_google_sign_in_path(code: "good", state: state)
    end

    assert_redirected_to session_menu_path
    assert_equal 1, identities(:amy).sessions.count
  end

  test "a new address signs up" do
    state = start_sign_in
    expect_google_to_identify "sam@newcomer.example"

    assert_difference -> { Identity.count }, 1 do
      get session_google_sign_in_path(code: "good", state: state)
    end

    assert_redirected_to new_signup_path
  end

  test "an address Google hasn't verified signs no one in" do
    state = start_sign_in
    expect_google_to_identify "amy@acme.example", verified: false

    get session_google_sign_in_path(code: "good", state: state)

    assert_redirected_to new_session_path
    assert_match "has no verified email address", flash[:alert]
    assert_empty identities(:amy).sessions
  end

  test "a mismatched state, a refusal or a failed code goes back to the sign-in page" do
    state = start_sign_in
    get session_google_sign_in_path(code: "good", state: "other")
    assert_redirected_to new_session_path
    assert_match "didn’t match", flash[:alert]

    get session_google_sign_in_path(code: "good", state: state)
    assert_match "didn’t match", flash[:alert]

    get session_google_sign_in_path(error: "access_denied", state: start_sign_in)
    assert_redirected_to new_session_path
    assert_match "Signing in with Google didn’t work", flash[:alert]

    state = start_sign_in
    @stubs.post(GoogleSignIn::TOKEN) { [ 400, {}, { error: "invalid_grant" }.to_json ] }
    get session_google_sign_in_path(code: "bad", state: state)
    assert_match "The Google sign-in couldn’t be verified", flash[:alert]
  end

  private
    def start_sign_in
      post session_google_sign_in_path

      location = URI(response.location)
      assert_equal "accounts.google.com", location.host
      query = Rack::Utils.parse_query(location.query)
      assert_equal %w[ google-app http://www.example.com/session/google ], query.values_at("client_id", "redirect_uri")
      assert_equal %w[ openid email profile ], query["scope"].split
      query["state"]
    end

    def expect_google_to_identify(email_address, verified: true)
      @stubs.post(GoogleSignIn::TOKEN) do |env|
        form = Rack::Utils.parse_query(env.body)
        assert_equal %w[ authorization_code good google-secret ], form.values_at("grant_type", "code", "client_secret")
        [ 200, { "Content-Type" => "application/json" }, { access_token: "tok", id_token: "x.y.z" }.to_json ]
      end
      @stubs.get(GoogleSignIn::USERINFO) do |env|
        assert_equal "Bearer tok", env.request_headers["Authorization"]
        [ 200, { "Content-Type" => "application/json" }, { sub: "1", email: email_address, email_verified: verified }.to_json ]
      end
    end
end
