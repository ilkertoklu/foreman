require "test_helper"

class Agents::Recipes::SetupsControllerTest < ActionDispatch::IntegrationTest
  include OfflineOAuthTestHelper

  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
  end

  test "a recipe opens on what it does, asks only what it needs, and says which of its tools are connected" do
    users(:amy_acme).connections.create!(integration_key: "gmail", access_token: "secret", status: :connected)

    with_oauth_apps(:google) { get new_agents_recipe_setup_path("unanswered_emails") }

    assert_select "h1", /Unanswered emails/
    assert_select ".sheet__lede", Agent::Recipe.find("unanswered_emails").summary
    assert_equal [ "When", "Uses" ], css_select(".agent-recipe .agent-facts dt").map(&:text)
    assert_select ".agent-recipe__tool", /Gmail\s*Connected/
    assert_select "input[name='agent[time_of_day]'][value='09:00']"
    assert_select "input[name='tools[mailbox]'][value=gmail]"
    assert_select "#recipe_start", "Set up the agent"
    assert_select "form#recipe_setup_form[action=?]", agents_recipe_setup_path("unanswered_emails")
    assert_select "button#recipe_details[formaction=?]:not([formmethod])", agents_recipe_draft_path("unanswered_emails")
    assert_select "button#recipe_try[formaction=?]", agents_recipe_trial_path("unanswered_emails")
  end

  test "making an agent from a recipe keeps the answer and its connected tool" do
    connection = users(:amy_acme).connections.create!(integration_key: "gmail", access_token: "secret", status: :connected)

    assert_difference -> { Agent.count }, 1 do
      with_oauth_apps :google do
        post agents_recipe_setup_path("unanswered_emails"), params: { tools: { mailbox: "gmail" }, agent: { time_of_day: "17:15", instructions: "Do something else" } }
      end
    end
    agent = Agent.last
    assert_redirected_to agent_path(agent)
    assert_equal "Unanswered emails", agent.name
    assert_equal "17:15", agent.time_of_day
    assert_equal Agent::Recipe.find("unanswered_emails").instructions, agent.instructions
    assert_equal [ connection.id ], agent.connection_ids
  end

  test "a recipe that waits for new mail watches the mailbox picked on its card" do
    users(:amy_acme).connections.create!(integration_key: "microsoft", access_token: "secret", status: :connected)

    with_oauth_apps :google, :microsoft do
      get new_agents_recipe_setup_path("inbox_triage", tools: { mailbox: "microsoft" })
      assert_select ".agent-recipe .agent-facts__fact:first-child dd", /When a new email arrives in Outlook/
      assert_select "input[name^='agent[watch_preset_inputs]']", count: 0

      get new_agents_recipe_setup_path("inbox_triage", tools: { mailbox: "gmail" })
      assert_select ".agent-recipe .agent-facts__fact:first-child dd", /When a new email arrives in Gmail/
      assert_select "input[name='agent[watch_preset_inputs][gmail_query]']"

      post agents_recipe_setup_path("inbox_triage"), params: { tools: { mailbox: "microsoft" } }
    end
    agent = Agent.last
    assert_redirected_to agent_path(agent)
    assert agent.triggered_by_outlook?
    assert agent.delivers_by_none?
  end

  test "a recipe whose tool isn't connected connects it first, then comes back and makes the agent by itself" do
    connect_offline(:hubspot, "HubSpot") do
      get new_agents_recipe_setup_path("crm_cleanup", tools: { crm: "hubspot" })
      assert_select "#recipe_start", "Connect HubSpot, then set it up"
      assert_select ".agent-recipe__option", count: 0

      assert_no_difference -> { Agent.count } do
        post agents_recipe_setup_path("crm_cleanup"), params: { tools: { crm: "hubspot" }, agent: { day_of_week: "3", time_of_day: "10:30" } }
      end
      assert_redirected_to %r{\Ahttps://auth\.example\.com/authorize}

      get connections_callback_url(script_name: "", code: "good")
      assert_redirected_to new_agents_recipe_setup_url("crm_cleanup", tools: { crm: "hubspot" })

      get new_agents_recipe_setup_path("crm_cleanup", tools: { crm: "hubspot" })
      assert_select "#recipe_start", "Set up the agent"
      assert_select "form#recipe_setup_form[data-auto-submit-immediately-value=true]"
      assert_select "input[name='agent[time_of_day]'][value='10:30']"

      assert_difference -> { Agent.count } do
        post agents_recipe_setup_path("crm_cleanup"), params: { tools: { crm: "hubspot" }, agent: { day_of_week: "3", time_of_day: "10:30" } }
      end
      assert_redirected_to agent_path(Agent.last)
      assert_equal "Every Wednesday at 10:30", Agent.last.schedule_summary
    end
  end

  test "cancelling the sign-in comes back to the recipe and forgets the answers, so connecting later makes nothing by itself" do
    connect_offline(:hubspot, "HubSpot") do
      post agents_recipe_setup_path("crm_cleanup"), params: { tools: { crm: "hubspot" }, agent: { day_of_week: "3", time_of_day: "10:30" } }
      get connections_callback_url(script_name: "", error: "access_denied")
      assert_redirected_to new_agents_recipe_setup_url("crm_cleanup", tools: { crm: "hubspot" })
      assert_equal "Connecting HubSpot was canceled.", flash[:alert]

      users(:amy_acme).connections.create!(integration_key: "hubspot", access_token: "t", status: :connected)
      get new_agents_recipe_setup_path("crm_cleanup", tools: { crm: "hubspot" })
      assert_select "#recipe_start", "Set up the agent"
      assert_select "form#recipe_setup_form[data-auto-submit-immediately-value=false]"
      assert_select "input[name='agent[time_of_day]'][value='10:30']", count: 0
    end
  end

  test "answers kept for a sign-in carry on by themselves for half an hour, then wait for a click" do
    connect_offline(:hubspot, "HubSpot") do
      post agents_recipe_setup_path("crm_cleanup"), params: { tools: { crm: "hubspot" }, agent: { day_of_week: "3", time_of_day: "10:30" } }
      users(:amy_acme).connections.find_by!(integration_key: "hubspot").connected!

      get new_agents_recipe_setup_path("crm_cleanup", tools: { crm: "hubspot" })
      assert_select "form#recipe_setup_form[data-auto-submit-immediately-value=true]"

      travel 31.minutes
      get new_agents_recipe_setup_path("crm_cleanup", tools: { crm: "hubspot" })
      assert_select "form#recipe_setup_form[data-auto-submit-immediately-value=false]"
      assert_select "input[name='agent[time_of_day]'][value='10:30']", count: 0
    end
  end

  test "a recipe that doesn't exist isn't found" do
    get new_agents_recipe_setup_path("missing")
    assert_response :not_found
  end
end
