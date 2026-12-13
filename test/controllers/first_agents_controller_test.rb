require "test_helper"

class FirstAgentsControllerTest < ActionDispatch::IntegrationTest
  include OfflineOAuthTestHelper

  setup do
    connect_offline :atlassian, "Jira and Confluence"
    within_account accounts(:acme)
    sign_in_as identities(:mike)
  end

  test "a newcomer lands on the wizard, and a new chat stays a new chat" do
    get root_path
    assert_redirected_to first_agent_path

    get new_chat_path
    assert_response :success
  end

  test "someone who has chatted or made an agent lands on a new chat" do
    sign_in_as identities(:amy)

    get root_path
    assert_response :success
    assert_select ".chat-start__greeting"
  end

  test "the first step asks what the person does, without a way back or out" do
    get first_agent_path

    assert_select "h1", "What kind of work do you do?"
    assert_select "a[href=?] .first-agent__row-name", first_agent_path(role: "marketing"), text: "Marketing"
    assert_select ".sheet__overline", "Step 1 of 3"
    assert_select "#first_agent_back", count: 0
    assert_select "#first_agent_skip", count: 0
    assert_select "#jump_panel", count: 0
  end

  test "the second step offers agents for the role, with a way back and a way out" do
    get first_agent_path(role: "software")

    assert_select "h1", "Pick your first agent"
    assert_select "a#first_agent_pick_stale_issues[href=?]", first_agent_path(role: "software", recipe: "stale_issues"), text: /Stale issues/
    assert_select "#first_agent_back[href=?]", first_agent_path
    assert_select "form[action=?] #first_agent_skip", first_agent_path, text: "Skip this and just chat"
  end

  test "a role whose tools can't be connected here points to every recipe instead" do
    get first_agent_path(role: "sales")

    assert_select ".first-agent__pick", count: 0
    assert_select ".first-agent__empty a[href=?]", agents_recipes_path
  end

  test "the third step asks when, names what it will connect and goes back to the role's agents" do
    get first_agent_path(role: "software", recipe: "stale_issues")

    assert_select "h1", "Stale issues"
    assert_select "select[name='agent[day_of_week]'] option[selected][value='1']", "Every Monday"
    assert_select "input[type=time][name='agent[time_of_day]'][value='09:30']"
    assert_select "#first_agent_start", "Connect Jira and Confluence, then start"
    assert_select "#first_agent_back[href=?]", first_agent_path(role: "software")
    assert_select "form[data-auto-submit-immediately-value=false]"
  end

  test "starting connects the missing tool first, then comes back and starts by itself" do
    post first_agent_path, params: { role: "software", recipe: "stale_issues", agent: { day_of_week: "3", time_of_day: "10:30" } }

    assert_redirected_to %r{\Ahttps://auth\.example\.com/authorize}
    assert users(:mike_acme).connections.sole.pending?

    get connections_callback_url(script_name: "", code: "good")
    assert_redirected_to first_agent_url(role: "software", recipe: "stale_issues")
    assert_equal "Jira and Confluence is connected.", flash[:notice]

    get first_agent_path(role: "software", recipe: "stale_issues")
    assert_select "#first_agent_start", "Start"
    assert_select "select[name='agent[day_of_week]'] option[selected][value='3']"
    assert_select "input[name='agent[time_of_day]'][value='10:30']"
    assert_select "form[data-auto-submit-immediately-value=true]"

    assert_difference -> { users(:mike_acme).agents.count } do
      post first_agent_path, params: { role: "software", recipe: "stale_issues", agent: { day_of_week: "3", time_of_day: "10:30" } }
    end
    agent = users(:mike_acme).agents.sole
    assert_redirected_to chat_path(agent.last_run)
    assert_equal "Every Wednesday at 10:30", agent.schedule_summary
    assert_equal users(:mike_acme).connections.ids, agent.connection_ids

    get root_path
    assert_response :success
  end

  test "a refused authorization comes back to the third step, which waits for another try" do
    post first_agent_path, params: { role: "software", recipe: "stale_issues", agent: { day_of_week: "5", time_of_day: "16:45" } }
    get connections_callback_url(script_name: "", error: "access_denied")

    assert_redirected_to first_agent_url(role: "software", recipe: "stale_issues")
    assert_equal "Connecting Jira and Confluence was canceled.", flash[:alert]

    get first_agent_path(role: "software", recipe: "stale_issues")
    assert_select "#first_agent_start", "Connect Jira and Confluence, then start"
    assert_select "form[data-auto-submit-immediately-value=false]"
  end

  test "a refused authorization forgets the answers, so connecting later doesn't start the agent by itself" do
    post first_agent_path, params: { role: "software", recipe: "stale_issues", agent: { day_of_week: "5", time_of_day: "16:45" } }
    get connections_callback_url(script_name: "", error: "access_denied")
    users(:mike_acme).connections.create!(integration_key: "atlassian", access_token: "t", status: :connected)

    get first_agent_path(role: "software", recipe: "stale_issues")
    assert_select "#first_agent_start", "Start"
    assert_select "form[data-auto-submit-immediately-value=false]"
    assert_select "input[name='agent[time_of_day]'][value='16:45']", count: 0
  end

  test "connecting from the settings afterwards goes back to the settings" do
    post first_agent_path, params: { role: "software", recipe: "stale_issues", agent: { day_of_week: "1", time_of_day: "09:00" } }
    post connections_path(integration: "atlassian")
    get connections_callback_url(script_name: "", code: "good")

    assert_redirected_to connections_url(script_name: accounts(:acme).slug)
  end

  test "a tool connected with a form is opened for the person" do
    post first_agent_path, params: { role: "software", recipe: "pending_reviews", agent: { time_of_day: "10:00" } }

    assert_redirected_to connections_path(service: "github", anchor: "integration_github")
    assert_empty users(:mike_acme).agents
  end

  test "a setup that can't be saved says why" do
    users(:mike_acme).connections.create!(integration_key: "atlassian", access_token: "t", status: :connected)

    post first_agent_path, params: { role: "software", recipe: "stale_issues", agent: { day_of_week: "1", time_of_day: "25:00" } }

    assert_response :unprocessable_content
    assert_select ".field__error", /HH:MM/
    assert_empty users(:mike_acme).agents
  end

  test "starting without a recipe goes back to choosing one" do
    post first_agent_path, params: { role: "sales", recipe: "proposal_draft" }

    assert_redirected_to first_agent_path(role: "sales")
  end

  test "skipping goes to a new chat and the wizard stops greeting" do
    delete first_agent_path

    assert_redirected_to new_chat_path
    get root_path
    assert_response :success
    assert_select ".chat-start__greeting"

    get first_agent_path
    assert_response :success
  end
end
