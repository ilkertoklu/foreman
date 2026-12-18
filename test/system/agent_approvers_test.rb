require "application_system_test_case"

class AgentApproversTest < ApplicationSystemTestCase
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
    @agent = agents(:daily_summary)
  end

  test "the approvers search has focus when the dialog opens, narrows the people as you type, and Enter ticks the best match without saving" do
    visit agent_path(@agent)
    within("#approvers") { click_on "Change" }

    assert_selector "#approvers_search:focus"
    find("#approvers_search").send_keys("mike")
    assert_selector "#approvers dialog fieldset label", count: 1, text: "Mike Davis"

    page.execute_script "document.querySelector('#approvers form').addEventListener('submit', () => window.approversSent = true)"
    find("#approvers_search").send_keys(:enter)
    assert_checked_field "Mike Davis"
    assert_nil page.evaluate_script("window.approversSent")

    click_on "Save"
    assert_no_selector "#approvers dialog[open]"
    assert_equal [ users(:amy_acme), users(:mike_acme) ], @agent.approvers.reload.sort_by(&:name)
  end
end
