require "test_helper"

class Teams::CallbacksControllerTest < ActionDispatch::IntegrationTest
  setup do
    stub_oauth_apps :microsoft
    within_account accounts(:acme)
    sign_in_as identities(:amy)
  end

  test "an admin's consent adds the organization's Teams to the account" do
    post account_teams_place_path
    expect_microsoft_organization "tenant-acme", "Acme Inc."

    get teams_place_callback_url(script_name: "", code: "good", state: consent_state)

    assert_redirected_to account_apps_url(anchor: "teams")
    place = accounts(:acme).teams_place
    assert_equal [ "tenant-acme", "Acme Inc.", users(:amy_acme) ], [ place.tenant_id, place.name, place.added_by ]
    assert place.answers_other_companies?
  end

  test "an organization another account already added stays there" do
    accounts(:globex).create_teams_place!(tenant_id: "tenant-acme", name: "Acme Inc.")

    post account_teams_place_path
    expect_microsoft_organization "tenant-acme", "Acme Inc."
    get teams_place_callback_url(script_name: "", code: "good", state: consent_state)

    assert_nil accounts(:acme).teams_place
    assert_equal "Acme Inc. is connected to another Foreman account. Remove it there first.", flash[:alert]
  end

  test "a refused, forged or replayed consent adds no Teams" do
    post account_teams_place_path
    state = consent_state
    get teams_place_callback_url(script_name: "", error: "access_denied", state: state)
    assert_equal "Teams wasn’t added. To add it, sign in as a Microsoft 365 admin and give permission.", flash[:alert]

    post account_teams_place_path
    get teams_place_callback_url(script_name: "", code: "good", state: "other")
    assert_redirected_to account_apps_url(anchor: "teams")
    assert_equal "The request to add Teams didn’t match. Try again.", flash[:alert]

    get teams_place_callback_url(script_name: "", code: "good", state: state)
    assert_redirected_to session_menu_url(script_name: "")
    assert_nil accounts(:acme).teams_place
  end

  private
    def consent_state
      Rack::Utils.parse_query(URI(response.location).query)["state"]
    end

    def expect_microsoft_organization(tenant_id, name)
      id_token = [ {}, { tid: tenant_id }, {} ].map { Base64.urlsafe_encode64(it.to_json, padding: false) }.join(".")
      @stubs.post("https://login.microsoftonline.com/common/oauth2/v2.0/token") do
        [ 200, { "Content-Type" => "application/json" }, { access_token: "tok", id_token: id_token }.to_json ]
      end
      @stubs.get("https://graph.microsoft.com/v1.0/organization") do |env|
        assert_equal "Bearer tok", env.request_headers["Authorization"]
        [ 200, { "Content-Type" => "application/json" }, { value: [ { displayName: name } ] }.to_json ]
      end
    end
end
