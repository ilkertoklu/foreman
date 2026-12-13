require "application_system_test_case"

class PageRefreshTest < ApplicationSystemTestCase
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
  end

  test "a dialog that saves back to its own page closes and leaves the page usable" do
    visit agent_path(agents(:daily_summary))
    find("button[aria-label='Change who sees it']").click
    select projects(:budget).name, from: "Project"
    click_on "Save"

    assert_text "#{agents(:daily_summary).name} moved to #{projects(:budget).name}"
    assert_no_selector "dialog[open]"
    assert_equal false, page.evaluate_script("document.querySelector(':modal') !== null")

    find("button[aria-label='Change who sees it']").click
    assert_selector "dialog[open]", text: "Who should see it?"
  end
end
