require "application_system_test_case"

class FirstAgentWizardTest < ApplicationSystemTestCase
  include OfflineOAuthTestHelper

  setup do
    within_account accounts(:acme)
    connect_straight_back :atlassian, "Jira and Confluence"
    sign_in_as identities(:mike)
  end

  test "a newcomer picks a role and an agent, goes back and forth, connects its tool and watches its first run" do
    visit root_path
    assert_selector "h1", text: "What kind of work do you do?"
    assert_no_selector "header.bar"

    click_on "Software"
    assert_selector "h1", text: "Pick your first agent"
    within("nav.crumbs") { click_on "What kind of work do you do?" }
    assert_selector "h1", text: "What kind of work do you do?"

    click_on "Software"
    click_on "Stale issues"
    assert_selector "h1", text: "Stale issues"
    within("nav.crumbs") { click_on "Pick your first agent" }
    assert_selector "h1", text: "Pick your first agent"

    click_on "Stale issues"
    select "Every Thursday", from: "When"
    fill_in "agent[time_of_day]", with: "11:15"
    click_on "Connect Jira and Confluence, then start"

    assert_title(/\AStale issues · /)
    agent = users(:mike_acme).agents.sole
    assert_equal "Every Thursday at 11:15", agent.schedule_summary
    assert_current_path chat_path(agent.last_run)
    assert users(:mike_acme).connections.sole.connected?
  end
end
