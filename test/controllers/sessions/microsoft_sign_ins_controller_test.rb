require "test_helper"

class Sessions::MicrosoftSignInsControllerTest < ActionDispatch::IntegrationTest
  setup do
    stub_oauth_apps :microsoft
  end

  test "the sign-in page offers Microsoft only when the Entra app is set up" do
    get new_session_path
    assert_select "form[action=?]", session_microsoft_sign_in_path, text: "Sign in with Microsoft"

    stub_env "MICROSOFT_CLIENT_ID" => nil
    get new_session_path
    assert_select "form[action=?]", session_microsoft_sign_in_path, count: 0
  end

  test "a known address signs straight in" do
    state = start_sign_in
    expect_microsoft_to_identify "AMY@acme.example"

    assert_no_difference -> { Identity.count } do
      get session_microsoft_sign_in_path(code: "good", state: state)
    end

    assert_redirected_to session_menu_path
    assert_equal 1, identities(:amy).sessions.count
  end

  test "signing in remembers the Microsoft account, which the Teams bot knows people by" do
    state = start_sign_in
    expect_microsoft_to_identify "mike@acme.example", id: "oid-mike", tenant_id: "tenant-acme"

    get session_microsoft_sign_in_path(code: "good", state: state)

    assert_equal %w[ tenant-acme oid-mike ], identities(:mike).reload.values_at(:microsoft_tenant_id, :microsoft_user_id)
  end

  test "a linked Microsoft account signs in to its own identity, whatever address it now reports" do
    state = start_sign_in
    expect_microsoft_to_identify "mike@acme.example", id: "oid-amy", tenant_id: "tenant-acme", verified_domains: %w[ other.example ]

    get session_microsoft_sign_in_path(code: "good", state: state)

    assert_redirected_to session_menu_path
    assert_equal 1, identities(:amy).sessions.count
    assert_equal 0, identities(:mike).sessions.count
    assert_nil identities(:mike).reload.microsoft_user_id
  end

  test "a work account whose tenant has not verified the address's domain cannot take that address" do
    expect_microsoft_to_identify "amy@acme.example", id: "oid-attacker", tenant_id: "tenant-evil", verified_domains: %w[ evil.example ]

    get session_microsoft_sign_in_path(code: "good", state: start_sign_in)

    assert_redirected_to new_session_path
    assert_match "domain isn’t verified in your Microsoft organization", flash[:alert]
    assert_equal 0, identities(:amy).sessions.count
    assert_equal %w[ tenant-acme oid-amy ], identities(:amy).reload.values_at(:microsoft_tenant_id, :microsoft_user_id)
  end

  test "an address on a domain the tenant has not verified does not sign up" do
    expect_microsoft_to_identify "sam@newcomer.example", tenant_id: "tenant-evil", verified_domains: %w[ evil.example ]

    assert_no_difference -> { Identity.count } do
      get session_microsoft_sign_in_path(code: "good", state: start_sign_in)
    end
    assert_redirected_to new_session_path
  end

  test "a verified domain only counts for the tenant that signed in" do
    expect_microsoft_to_identify "mike@acme.example", id: "oid-attacker", tenant_id: "tenant-evil", verified_domains: %w[ acme.example ], organization_id: "tenant-acme"

    get session_microsoft_sign_in_path(code: "good", state: start_sign_in)

    assert_redirected_to new_session_path
    assert_equal 0, identities(:mike).sessions.count
  end

  test "a personal Microsoft account signs in with its address" do
    expect_microsoft_to_identify "mike@acme.example", id: "oid-personal", tenant_id: MicrosoftSignIn::PERSONAL_ACCOUNTS_TENANT_ID, verified_domains: nil

    get session_microsoft_sign_in_path(code: "good", state: start_sign_in)

    assert_redirected_to session_menu_path
    assert_equal 1, identities(:mike).sessions.count
    assert_equal "oid-personal", identities(:mike).reload.microsoft_user_id
  end

  test "a new address signs up" do
    state = start_sign_in
    expect_microsoft_to_identify "sam@newcomer.example"

    assert_difference -> { Identity.count }, 1 do
      get session_microsoft_sign_in_path(code: "good", state: state)
    end

    assert_redirected_to new_signup_path
  end

  test "a mismatched state or a refusal goes back to the sign-in page" do
    state = start_sign_in
    get session_microsoft_sign_in_path(code: "good", state: "other")
    assert_redirected_to new_session_path
    assert_match "didn’t match", flash[:alert]

    get session_microsoft_sign_in_path(code: "good", state: state)
    assert_match "didn’t match", flash[:alert]

    get session_microsoft_sign_in_path(error: "access_denied", state: start_sign_in)
    assert_redirected_to new_session_path
    assert_match "Signing in with Microsoft didn’t work", flash[:alert]
  end

  private
    def start_sign_in
      post session_microsoft_sign_in_path

      location = URI(response.location)
      assert_equal "login.microsoftonline.com", location.host
      query = Rack::Utils.parse_query(location.query)
      assert_equal "http://www.example.com/session/microsoft", query["redirect_uri"]
      assert_includes query["scope"].split, "User.Read"
      query["state"]
    end

    def expect_microsoft_to_identify(email_address, id: "oid-1", tenant_id: "tenant-1", verified_domains: [ email_address.split("@").last.downcase ], organization_id: tenant_id)
      id_token = [ {}, { tid: tenant_id }, {} ].map { Base64.urlsafe_encode64(it.to_json, padding: false) }.join(".")
      @stubs.post("https://login.microsoftonline.com/common/oauth2/v2.0/token") do |env|
        form = Rack::Utils.parse_query(env.body)
        assert_equal %w[ authorization_code good app-secret ], form.values_at("grant_type", "code", "client_secret")
        [ 200, { "Content-Type" => "application/json" }, { access_token: "tok", id_token: id_token }.to_json ]
      end
      @stubs.get("https://graph.microsoft.com/v1.0/me") do |env|
        assert_equal "Bearer tok", env.request_headers["Authorization"]
        [ 200, { "Content-Type" => "application/json" }, { id: id, mail: email_address, userPrincipalName: "x" }.to_json ]
      end
      if verified_domains
        @stubs.get("https://graph.microsoft.com/v1.0/organization") do |env|
          assert_equal "Bearer tok", env.request_headers["Authorization"]
          organization = { id: organization_id, verifiedDomains: verified_domains.map { { name: it } } }
          [ 200, { "Content-Type" => "application/json" }, { value: [ organization ] }.to_json ]
        end
      end
    end
end
