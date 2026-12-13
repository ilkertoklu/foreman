require "application_system_test_case"

class AgentListTest < ApplicationSystemTestCase
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
  end

  test "typing narrows the agents by name or instructions and hides the groups left empty" do
    visit agents_path

    fill_in "Search agents", with: "AMOUNT"
    assert_selector ".agent-row__name", text: "Summarize invoices"
    assert_no_selector ".agent-row__name", text: "Daily support summary"

    fill_in "Search agents", with: "shipping"
    assert_no_selector ".agent-row"
    assert_no_selector ".agents__state"
    assert_selector "[role=status]", text: "No matching agents", visible: :all

    fill_in "Search agents", with: ""
    assert_selector ".agent-row__name", text: "Daily support summary"
    assert_selector ".agent-row__name", text: "Summarize invoices"
  end

  test "typing a straight apostrophe finds a name written with a typographic one" do
    agents(:daily_summary).update!(name: "Jira’s new issues")
    visit agents_path

    fill_in "Search agents", with: "Jira's"
    assert_selector ".agent-row__name", text: "Jira’s new issues"
    assert_no_selector ".agent-row__name", text: "Summarize invoices"
  end
end
