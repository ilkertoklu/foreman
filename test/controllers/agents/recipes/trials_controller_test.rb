require "test_helper"

class Agents::Recipes::TrialsControllerTest < ActionDispatch::IntegrationTest
  include OfflineOAuthTestHelper

  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
  end

  test "a recipe tries right away when its tools are connected" do
    post agents_recipe_trial_path("expense_receipts")

    trial = Chat.last
    assert_redirected_to chat_path(trial)
    assert trial.rehearsal?
    assert_equal Agent::Recipe.find("expense_receipts").instructions, trial.acting_agent.instructions
  end

  test "a recipe whose tool isn't connected connects it first, then comes back to its card and tries it by itself once" do
    connect_offline(:hubspot, "HubSpot") do
      get new_agents_recipe_setup_path("crm_cleanup", tools: { crm: "hubspot" })
      assert_select "#recipe_try[disabled][aria-describedby=recipe_try_note]:not([title])"
      assert_select "p#recipe_try_note.agent-recipe__note", "To try it, first connect HubSpot."

      assert_no_difference -> { Chat.count } do
        post agents_recipe_trial_path("crm_cleanup"), params: { tools: { crm: "hubspot" }, agent: { day_of_week: "3", time_of_day: "10:30" } }
      end
      assert_redirected_to %r{\Ahttps://auth\.example\.com/authorize}

      get connections_callback_url(script_name: "", code: "good")
      assert_redirected_to new_agents_recipe_setup_url("crm_cleanup", tools: { crm: "hubspot" })

      get new_agents_recipe_setup_path("crm_cleanup", tools: { crm: "hubspot" })
      assert_select "form#recipe_setup_form[data-auto-submit-immediately-value=true]"
      assert_select "input[name='agent[time_of_day]'][value='10:30']"
      assert_select "#recipe_try:not([disabled])[formaction=?][data-auto-submit-target=submitter]", agents_recipe_trial_path("crm_cleanup")
      assert_select "#recipe_start.btn--outline", "Set up the agent"

      get new_agents_recipe_setup_path("crm_cleanup", tools: { crm: "hubspot" })
      assert_select "form#recipe_setup_form[data-auto-submit-immediately-value=true]", count: 0
    end
  end

  test "cancelling the sign-in of a try comes back to the recipe, which waits for another click" do
    connect_offline(:hubspot, "HubSpot") do
      post agents_recipe_trial_path("crm_cleanup"), params: { tools: { crm: "hubspot" }, agent: { day_of_week: "3", time_of_day: "10:30" } }
      get connections_callback_url(script_name: "", error: "access_denied")
      assert_redirected_to new_agents_recipe_setup_url("crm_cleanup", tools: { crm: "hubspot" })
      assert_equal "Connecting HubSpot was canceled.", flash[:alert]

      get new_agents_recipe_setup_path("crm_cleanup", tools: { crm: "hubspot" })
      assert_select "form#recipe_setup_form[data-auto-submit-immediately-value=false]"
      assert_select "#recipe_try[disabled]"
      assert_select "[data-auto-submit-target=submitter]", count: 0
    end
  end

  test "a try left at the provider without an answer doesn't send the person back there by itself" do
    connect_offline(:hubspot, "HubSpot") do
      post agents_recipe_trial_path("crm_cleanup"), params: { tools: { crm: "hubspot" }, agent: { day_of_week: "3", time_of_day: "10:30" } }

      get new_agents_recipe_setup_path("crm_cleanup", tools: { crm: "hubspot" })
      assert_select "form#recipe_setup_form[data-auto-submit-immediately-value=false]"
      assert_select "#recipe_try[disabled]"
      assert_select "input[name='agent[time_of_day]'][value='10:30']"
    end
  end

  test "a try whose sign-in can't start comes back to the recipe, which waits for another click" do
    connect_unreachable(:hubspot, "HubSpot") do
      assert_no_difference -> { users(:amy_acme).connections.count } do
        post agents_recipe_trial_path("crm_cleanup"), params: { tools: { crm: "hubspot" }, agent: { day_of_week: "3", time_of_day: "10:30" } }
      end
      assert_redirected_to new_agents_recipe_setup_url("crm_cleanup", tools: { crm: "hubspot" })
      assert_equal "HubSpot couldn’t connect. Try again in a few minutes.", flash[:alert]

      get new_agents_recipe_setup_path("crm_cleanup", tools: { crm: "hubspot" })
      assert_select "form#recipe_setup_form[data-auto-submit-immediately-value=false]"
      assert_select "[data-auto-submit-target=submitter]", count: 0
    end
  end

  test "a try left halfway at the sign-in doesn't turn making the agent into a try" do
    connect_offline(:hubspot, "HubSpot") do
      post agents_recipe_trial_path("crm_cleanup"), params: { tools: { crm: "hubspot" } }
      post agents_recipe_setup_path("crm_cleanup"), params: { tools: { crm: "hubspot" }, agent: { day_of_week: "3", time_of_day: "10:30" } }

      get connections_callback_url(script_name: "", code: "good")
      get new_agents_recipe_setup_path("crm_cleanup", tools: { crm: "hubspot" })
      assert_select "form#recipe_setup_form[data-auto-submit-immediately-value=true]"
      assert_select "[data-auto-submit-target=submitter]", count: 0
    end
  end
end
