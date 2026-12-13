require "application_system_test_case"

class ProjectsTest < ApplicationSystemTestCase
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:mike)
  end

  test "a new project starts from the projects page, invite-only, with the people ticked on it" do
    visit projects_path
    click_on "New project"

    assert_field "Name", focused: true
    assert_checked_field "Only people who are invited"
    assert_checked_field "Mike Davis", disabled: true
    assert_checked_field "Amy Young", disabled: true

    fill_in "Name", with: "Launch"
    fill_in "Description", with: "Chats for the October launch"
    check "Morgan"
    click_on "Create the project"

    assert_selector "h1", text: "Launch"
    assert_selector "#project_audience", text: "Only people who are invited"
    assert_selector "##{dom_id(users(:customer_acme), :project_person)}", text: "Morgan"
  end

  test "a project the server turns away puts the cursor back on its name, each time, and still asks before it's left" do
    visit new_project_path
    fill_in "Name", with: "   "
    fill_in "Description", with: "October launch"
    click_on "Create the project"

    assert_selector "#project_name_error"
    assert_field "Name", focused: true

    click_on "Create the project"
    assert_field "Name", focused: true
    assert_field "Description", with: "October launch"

    click_on "Cancel"
    within("#confirm") { assert_text "Unsaved changes will be lost." }
  end

  test "a project's settings save as they change" do
    visit project_path(projects(:budget))
    click_on "Settings"

    choose "Only people who are invited"
    assert_selector ".project-form__status", text: "Saved"
    uncheck "Morgan"
    fill_in "Name", with: "Budget 2027"
    find_field("Name").send_keys(:tab)
    assert_selector ".project-form__status", text: "Saved"

    click_on "Done"
    assert_selector "h1", text: "Budget 2027"
    assert_selector "#project_audience", text: "Only people who are invited"
    assert_no_selector "##{dom_id(users(:customer_acme), :project_person)}"
  end

  test "a project's instructions are written on their own page and save as they change" do
    visit project_path(projects(:budget))
    click_on "Instructions"

    assert_selector "h1", text: "Instructions"
    assert_selector ".instructions__count", text: /0\s*%\s*used/
    click_on "Add these headings"
    assert_field "The project’s instructions, in Markdown", with: /\A## This project/
    assert_no_button "Add these headings"
    assert_selector ".instructions__count", text: /1\s*%\s*used/
    fill_in "The project’s instructions, in Markdown", with: "Write amounts in thousands of dollars."
    find_field("The project’s instructions, in Markdown").send_keys(:tab)
    assert_selector ".project-form__status", text: "Saved"
    assert_equal "Write amounts in thousands of dollars.", projects(:budget).reload.instructions

    within(".crumbs") { click_on "2026 budget" }
    click_on "Templates"
    assert_selector "#templates h2", text: "Templates"
  end

  test "leaving a half-filled new project asks first" do
    visit new_project_path
    fill_in "Name", with: "Launch"
    click_on "Cancel"

    within("#confirm") do
      assert_text "Leave this page?"
      assert_text "Unsaved changes will be lost."
      click_on "Leave"
    end
    assert_current_path projects_path
  end

  test "on a phone a project and the list of projects read without scrolling sideways" do
    page.current_window.resize_to 390, 844
    visit project_path(projects(:budget))

    assert_link "New chat here"
    assert_link "Instructions"
    assert_no_horizontal_scroll

    visit projects_path
    assert_selector ".projects__row", text: "2026 budget"
    assert_no_horizontal_scroll
  end
end
