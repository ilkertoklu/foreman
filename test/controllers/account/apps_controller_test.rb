require "test_helper"

class Account::AppsControllerTest < ActionDispatch::IntegrationTest
  setup do
    stub_oauth_apps :microsoft
    within_account accounts(:acme)
    sign_in_as identities(:amy)
  end

  test "an owner sees how to add Teams" do
    get account_apps_path

    assert_select "h1", "Apps"
    assert_select "#chat_apps .settings__row", /Microsoft Teams/
    assert_select "form[action=?] button", account_teams_place_path, "Add to Teams"
  end

  test "an owner picks among the shared agents the one that answers in Teams" do
    agent = agents(:daily_summary)
    agent.update!(project: projects(:budget))
    accounts(:acme).create_teams_place!(tenant_id: "tenant-acme", name: "Acme Inc.")

    get account_apps_path

    assert_equal [ "No agent yet", agent.name ], css_select("#teams select[name='teams_place[agent_id]'] option").map(&:text)
  end

  test "members don't manage apps" do
    sign_in_as identities(:mike)

    get account_apps_path

    assert_response :forbidden
  end
end
