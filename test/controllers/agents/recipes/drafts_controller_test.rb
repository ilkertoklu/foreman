require "test_helper"

class Agents::Recipes::DraftsControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
  end

  test "a recipe's answers open the details form with the answers in its address and the form's token left out" do
    post agents_recipe_draft_path("stale_issues"), params: {
      authenticity_token: "form-token", tools: { issues: "gitlab", other: "x" }, project_id: projects(:acme_hq).id,
      agent: { day_of_week: 3, time_of_day: "10:30", name: "Another name" }
    }

    assert_redirected_to new_agents_recipe_agent_path("stale_issues", tools: { issues: "gitlab" }, project_id: projects(:acme_hq).id, agent: { day_of_week: 3, time_of_day: "10:30" })
    assert_not_includes response.location, "authenticity_token"

    follow_redirect!
    assert_select "select[name='agent[day_of_week]'] option[selected][value='3']"
    assert_select "input[name='agent[time_of_day]'][value='10:30']"
  end
end
