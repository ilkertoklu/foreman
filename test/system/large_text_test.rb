require "application_system_test_case"

class LargeTextTest < ApplicationSystemTestCase
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
  end

  test "with the browser's text twice as large a laptop gets the phone's bar, the places on a row of their own" do
    page.current_window.resize_to 1100, 844
    visit new_chat_path
    assert_equal 1, rows_in_the_bar

    use_browser_text_size 32
    visit new_chat_path
    assert_equal 2, rows_in_the_bar
    assert_no_horizontal_scroll
  end

  private
    def rows_in_the_bar
      evaluate_script(<<~JS)
        new Set([ ".bar__brand", ".bar__places" ].map(selector => Math.round(document.querySelector(selector).getBoundingClientRect().top / 24))).size
      JS
    end
end
