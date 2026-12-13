require "application_system_test_case"

class AutosaveTest < ApplicationSystemTestCase
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
  end

  test "a refused name comes back marked by the server, and the next save clears the mark" do
    visit edit_profile_path

    fill_in "Full name", with: ""
    assert_selector "#name .settings__status", text: "Not saved"
    assert_selector "#user_name[aria-invalid=true]"
    assert_selector "#user_name_error", text: "can’t be blank"

    fill_in "Full name", with: "Amy Brooks"
    assert_selector "#name .settings__status", text: "Saved"
    assert_no_selector "#user_name_error"
    assert_no_selector "#user_name[aria-invalid]"
    assert_equal "Amy Brooks", users(:amy_acme).reload.name
  end

  test "what is typed after a save is kept on the page and sent too" do
    visit edit_profile_path

    field = find_field("Full name")
    field.fill_in with: "Amy"
    assert_selector "#name .settings__status", text: "Saved"
    field.send_keys " Brooks", :tab

    assert_eventually("The second half was never saved") { users(:amy_acme).reload.name == "Amy Brooks" }
    assert_field "Full name", with: "Amy Brooks"
  end

  test "a change not yet sent leaves with the person" do
    visit billing_path

    fill_in "Monthly limit per person", with: "250"
    within("nav[aria-label=Settings]") { click_on "Profile" }

    assert_selector "h1", text: "Profile"
    assert_eventually("The budget typed before leaving was lost") { accounts(:acme).reload.member_credit_budget == 250 }
  end

  test "a save that can't reach the server says so and is sent again on request" do
    visit edit_profile_path

    page.driver.browser.network.offline = true
    find("label", text: "Single-key shortcuts").click
    within("#preferences") { assert_selector "[role=alert]", text: "We couldn’t reach the server" }

    page.driver.browser.network.offline = false
    within("#preferences") { click_on "Try again" }
    assert_selector "#preferences .settings__status", text: "Saved"
    assert_no_selector "#preferences [role=alert]"
    assert_not users(:amy_acme).reload.single_key_shortcuts?
  end
end
