require "application_system_test_case"

class AgentKeepersTest < ApplicationSystemTestCase
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
    @agent = agents(:daily_summary)
  end

  test "the approvers search has focus when the dialog opens, narrows the people as you type, and Enter ticks the best match without saving" do
    visit agent_path(@agent)
    within("#keepers") { click_on "Change" }

    assert_selector "#keepers_search:focus"
    find("#keepers_search").send_keys("mike")
    assert_selector "#keepers dialog fieldset label", count: 1, text: "Mike Davis"

    page.execute_script "document.querySelector('#keepers form').addEventListener('submit', () => window.keepersSent = true)"
    find("#keepers_search").send_keys(:enter)
    assert_checked_field "Mike Davis"
    assert_nil page.evaluate_script("window.keepersSent")

    click_on "Save"
    assert_no_selector "#keepers dialog[open]"
    assert_equal [ users(:amy_acme), users(:mike_acme) ], @agent.keepers.reload.sort_by(&:name)
  end
end
