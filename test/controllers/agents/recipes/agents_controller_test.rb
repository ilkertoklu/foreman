require "test_helper"

class Agents::Recipes::AgentsControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
  end

  test "a recipe's details open the whole form filled from the recipe" do
    get new_agents_recipe_agent_path("morning_briefing")
    assert_select "input[name='agent[trigger_choice]'][value=schedule][checked]"
    assert_select "input[name='agent[name]'][value=?]", "Morning briefing"
  end

  test "the details form opens with the answers given on the recipe's card, and only those" do
    get new_agents_recipe_agent_path("weekly_pipeline_review", agent: { day_of_week: 3, time_of_day: "10:30", name: "Another name" })
    assert_select "select[name='agent[day_of_week]'] option[selected][value='3']"
    assert_select "input[name='agent[time_of_day]'][value='10:30']"
    assert_select "input[name='agent[name]'][value=?]", "Weekly pipeline review"
  end

  test "the details form makes the agent from what it says, and keeps itself when something is missing" do
    get new_agents_recipe_agent_path("morning_briefing")
    assert_select "form#agent_form[action=?]", agents_recipe_agent_path("morning_briefing")
    assert_select "#agent_try[formaction=?]", agents_trials_path

    assert_no_difference -> { Agent.count } do
      post agents_recipe_agent_path("morning_briefing"), params: { agent: { name: "Morning", instructions: "", trigger_choice: "manual" } }
    end
    assert_response :unprocessable_content
    assert_select "form#agent_form[action=?] input[name='agent[name]'][value=Morning]", agents_recipe_agent_path("morning_briefing")

    assert_difference -> { Agent.count } do
      post agents_recipe_agent_path("morning_briefing"), params: { agent: { name: "Morning", instructions: "Sum up the day.", trigger_choice: "manual" } }
    end
    assert_redirected_to agent_path(Agent.last)
    assert_equal "Sum up the day.", Agent.last.instructions
  end
end
