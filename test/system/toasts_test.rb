require "application_system_test_case"

class ToastsTest < ApplicationSystemTestCase
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
  end

  test "an alert reads out at the top and closes from its button" do
    visit chat_path(id: 0)

    assert_selector ".toaster [role=alert]", text: "That chat doesn’t exist anymore."

    find(".toaster button[aria-label='Close']").send_keys(:enter)
    assert_no_selector ".toaster [role=alert]"
  end

  test "on a phone and a wide screen the slip lies between the bar and the page, covering neither" do
    [ [ 390, 844 ], [ 1440, 900 ] ].each do |width, height|
      page.current_window.resize_to width, height
      visit chat_path(id: 0)
      assert_selector ".toaster [role=alert]"

      assert_eventually("The slip covers the bar or the page") do
        bar, toast, sheet = evaluate_script(<<~JS)
          [ ".bar", ".toaster .toast", "main.sheet" ].map(selector => document.querySelector(selector).getBoundingClientRect()).map(({ top, bottom }) => [ top, bottom ])
        JS
        toast.first >= bar.last && toast.last <= sheet.first
      end
    end
  end
end
