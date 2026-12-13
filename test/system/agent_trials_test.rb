require "application_system_test_case"

class AgentTrialsTest < ApplicationSystemTestCase
  include OfflineOAuthTestHelper

  setup do
    within_account accounts(:acme)
    @amy = users(:amy_acme)
    sign_in_as identities(:amy)
  end

  test "an agent tried from the form runs once in a new chat, and the change it would make is a card that can't be approved" do
    connection = connect_fake_tools(@amy)
    visit new_agent_path
    fill_in "Instructions", with: "Delete closed tickets."
    check "Fake Tools"

    within(".agent-form__try") { click_on "Try it" }

    assert_selector "h1", text: "New agent · Rehearsal"
    assert_selector ".badge", text: "Rehearsal"
    trial = @amy.chats.order(:id).last
    assert_equal [ connection ], trial.connections
    assert_equal 0, @amy.agents.where(instructions: "Delete closed tickets.").count

    stub_replies tool_call(:fake_tools_delete_ticket, number: "1042"), "In the rehearsal, 1042 would have been deleted."
    respond(trial)
    visit chat_path(trial)

    within(".approval--signed", text: /Rehearsal · Fake Tools/i) do
      assert_text "1042"
      assert_text "This is a rehearsal, so nothing changed."
      assert_no_button "Approve"
      assert_no_button "Deny"
    end
    assert_empty fake_tools.calls
  end

  test "a recipe on the new chat card connects its missing tool and is tried as soon as it comes back" do
    connect_straight_back :google_calendar, "Google Calendar"

    visit new_chat_path(welcome: true)
    within(".welcome__featured") do
      assert_text "Trying it doesn’t change anything."
      click_on "Connect Google Calendar and try it"
    end

    assert_selector ".badge", text: "Rehearsal"
    assert_selector "h1", text: "Morning briefing · Rehearsal"
    assert @amy.connections.exists?(integration_key: "google_calendar")
    assert_equal @amy.connections.where(integration_key: "google_calendar").ids, @amy.chats.order(:id).last.connections.map(&:id)

    go_back
    assert_selector "#recipe_try"
    assert_no_selector "form#recipe_setup_form[data-auto-submit-immediately-value=true]"
  end
end
