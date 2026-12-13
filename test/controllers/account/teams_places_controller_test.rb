require "test_helper"

class Account::TeamsPlacesControllerTest < ActionDispatch::IntegrationTest
  setup do
    stub_oauth_apps :microsoft
    within_account accounts(:acme)
    sign_in_as identities(:amy)
  end

  test "an owner adds Teams by signing in with Microsoft as an admin of the organization" do
    post account_teams_place_path

    query = Rack::Utils.parse_query(URI(response.location).query)
    assert_equal [ "admin_consent", "http://www.example.com/teams/callback" ], query.values_at("prompt", "redirect_uri")
  end

  test "an owner picks the shared agent that answers and whether people from other companies hear back" do
    agent = agents(:daily_summary)
    agent.update!(project: projects(:budget))
    place = accounts(:acme).create_teams_place!(tenant_id: "tenant-acme", name: "Acme Inc.")

    patch account_teams_place_path, params: { teams_place: { agent_id: agent.id, answers_other_companies: "0" } }, as: :turbo_stream
    assert_response :success
    assert_equal [ agent, false ], [ place.reload.agent, place.answers_other_companies? ]

    patch account_teams_place_path, params: { teams_place: { agent_id: agents(:invoices).id, answers_other_companies: "1" } }, as: :turbo_stream
    assert_response :unprocessable_content
    assert_turbo_stream(action: :replace, target: "teams_place_form", status: :unprocessable_content) { assert_select ".field__error" }
    assert_equal [ agent, false ], [ place.reload.agent, place.answers_other_companies? ], "nothing saved from a refused choice"
  end

  test "an owner removes Teams" do
    accounts(:acme).create_teams_place!(tenant_id: "tenant-acme", name: "Acme Inc.")

    delete account_teams_place_path

    assert_redirected_to account_apps_path
    assert_nil accounts(:acme).reload.teams_place
  end

  test "members don't add Teams" do
    sign_in_as identities(:mike)

    post account_teams_place_path

    assert_response :forbidden
  end
end
