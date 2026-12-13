require "application_system_test_case"

class SwitchesTest < ApplicationSystemTestCase
  test "a switch that is on draws its knob in the blue's own white in the light theme and the dark one" do
    within_account accounts(:acme)
    sign_in_as identities(:amy)

    %w[ light dark ].each do |theme|
      page.driver.browser.cookies.set name: "theme", value: theme, url: current_url
      visit edit_profile_path

      knob = find("input.switch:checked").evaluate_script(%(getComputedStyle(this, "::before").backgroundColor))
      assert_equal "rgb(255, 255, 255)", knob, "in the #{theme} theme"
    end
  end
end
