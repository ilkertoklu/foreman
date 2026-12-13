require "application_system_test_case"

class TouchTargetsTest < ApplicationSystemTestCase
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
    page.current_window.resize_to 390, 844
  end

  test "under a finger a field and every button is a 44px target" do
    touch_screen
    visit edit_agent_path(agents(:daily_summary))
    assert_eventually("A field or a button is under 44px") { [ height_of("#agent_form .input"), height_of(".agent-form__bar [type=submit]") ] == [ 44, 44 ] }
  end

  test "under a finger a list choice in the jump panel takes the tap 44px around it" do
    touch_screen
    visit chats_path
    open_jump_panel
    choice = find("#jump_panel .jump-panel__view", match: :first)

    assert_eventually("The choice doesn't take the tap 44px around it") do
      (page.evaluate_script(<<~JS, choice) - 44).abs <= 1
        (choice => { const r = choice.getBoundingClientRect(), x = r.left + r.width / 2; let top = r.top + 1, bottom = r.bottom - 1;
          while (choice.contains(document.elementFromPoint(x, top - 0.25))) top -= 0.25;
          while (choice.contains(document.elementFromPoint(x, bottom + 0.25))) bottom += 0.25;
          return bottom - top; })(arguments[0])
      JS
    end
  end

  private
    def touch_screen
      page.driver.browser.page.command("Emulation.setTouchEmulationEnabled", enabled: true, maxTouchPoints: 1)
    end

    def height_of(selector)
      page.evaluate_script("document.querySelector(#{selector.to_json}).getBoundingClientRect().height").round
    end
end
