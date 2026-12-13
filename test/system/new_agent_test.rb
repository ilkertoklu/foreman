require "application_system_test_case"

class NewAgentTest < ApplicationSystemTestCase
  include OfflineOAuthTestHelper

  setup do
    within_account accounts(:acme)
    connect_straight_back :atlassian, "Jira and Confluence"
    sign_in_as identities(:mike)
  end

  test "an area's recipes open in place, a recipe sets up on its sheet, connects its tool and makes the agent" do
    visit agents_recipes_path
    assert_selector "h1", text: "What should your agent do?"
    assert_field "chat[content]", with: ChatsHelper::AGENT_REQUEST

    click_on AgentsHelper::EXAMPLE_REQUESTS.first
    assert_field "chat[content]", with: ChatsHelper::AGENT_REQUEST + AgentsHelper::EXAMPLE_REQUESTS.first

    within(".recipe-category", text: "Developer assistant") { find("a.recipe-category__all").click }
    assert_selector ".recipe-gallery__areas a[aria-current=page]", text: "Software development"
    assert_current_path agents_recipes_path(category: "software")

    click_on "Stale issues"
    assert_selector "h1", text: "Stale issues"
    while_the_page_is_slow_to_answer do
      click_on "Jira and Confluence"
      select "Every Wednesday", from: "agent_day_of_week"
      fill_in "agent_time_of_day", with: "10:30"
    end
    assert_selector ".agent-recipe__option[aria-current]", text: "Jira and Confluence"
    assert_select "agent_day_of_week", selected: "Every Wednesday"
    assert_field "agent_time_of_day", with: "10:30"

    click_on "Connect Jira and Confluence, then set it up"
    assert_selector "#agent_card", text: /Wednesday at 10:30/
    agent = users(:mike_acme).agents.sole
    assert_equal "Stale issues", agent.name
    assert_equal users(:mike_acme).connections.where(integration_key: "atlassian").ids, agent.connection_ids
  end

  test "the addresses for results are asked only while results go by email" do
    visit new_agent_path
    assert_field "agent_recipients"

    choose "agent_delivery_none"
    assert_no_field "agent_recipients"

    choose "agent_delivery_email"
    assert_field "agent_recipients"
  end

  test "editing a recipe's details keeps the day, time and tool set on its card" do
    visit new_agents_recipe_setup_path("stale_issues")
    click_on "GitLab"
    assert_selector ".agent-recipe__option[aria-current]", text: "GitLab"
    select "Every Wednesday", from: "agent_day_of_week"
    fill_in "agent_time_of_day", with: "10:30"

    click_on "Edit the details"
    assert_field "agent_name", with: "Stale issues"
    assert_select "agent_day_of_week", selected: "Wednesday"
    assert_field "agent_time_of_day", with: "10:30"
    assert_current_path(/tools%5Bissues%5D=gitlab/)
  end

  test "editing a watching recipe's details keeps what it was told to watch" do
    visit new_agents_recipe_setup_path("inbox_triage")
    fill_in "agent_watch_preset_inputs_gmail_query", with: "from:orders@supplier.example"

    click_on "Edit the details"
    assert_field "agent_name", with: "Inbox triage"
    assert_field "agent_watch_preset_inputs_gmail_query", with: "from:orders@supplier.example"
  end

  test "the form folds the trigger it starts with, opens again to change it, and counts what is filled" do
    visit new_agent_path
    assert_eventually("The form counts something filled") { filled_marks == [ "○", "○" ] }
    within ".agent-when" do
      assert_no_button "Change"

      find("label.agent-when__choice", text: "On a schedule").click
      assert_button "Change"
      assert_no_selector "label.agent-when__choice", text: "When you ask"
      assert_selector "select[name='agent[frequency]']"

      click_on "Change"
      find("input[name='agent[trigger_choice]'][value=schedule]:focus", visible: :all).send_keys(:right)
      assert_selector "input[name='agent[trigger_choice]'][value=manual]:checked", visible: :all
      assert_selector "label.agent-when__choice", text: "Gmail"
      find("input[name='agent[trigger_choice]'][value=manual]:focus", visible: :all).send_keys(:enter)
      assert_no_selector "label.agent-when__choice", text: "On a schedule"
      assert_button "Change", focused: true
      assert_no_selector "label.agent-when__choice", text: "On a schedule"
      assert_text "press “Run now”"
    end

    fill_in "agent_instructions", with: "Write me a summary of the day."
    assert_eventually("The form doesn't count both parts filled") { filled_marks == [ "✓", "✓" ] }
    fill_in "agent_name", with: "Day summary"
    click_on "Set up the agent"

    assert_selector "h1#agent_title", text: "Day summary"
    assert users(:mike_acme).agents.sole.triggered_by_manual?
  end

  private
    def while_the_page_is_slow_to_answer
      page.execute_script <<~JS
        const answered = new Promise(answer => window.answerHeldRequests = answer)
        const fetchNow = window.fetch
        window.fetch = (...request) => answered.then(() => fetchNow.apply(window, request))
        window.nextPageLoaded = new Promise(loaded => addEventListener("turbo:load", loaded, { once: true }))
      JS
      yield
      page.evaluate_async_script "answerHeldRequests(); nextPageLoaded.then(arguments[0])"
    end

    def filled_marks
      evaluate_script(%([ ...document.querySelectorAll(".agent-form__part--when, .agent-form__part--does") ].map(part => getComputedStyle(part, "::after").content))).map { it[/[○✓]/] }
    end
end
