require "application_system_test_case"

class MenusTest < ApplicationSystemTestCase
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
  end

  test "Tab out of either end of the jump panel closes it and gives focus back to the bar's button" do
    visit new_chat_path

    click_on "Search or jump to"
    assert_selector ".jump-panel__search-input:focus"
    page.send_keys([ :shift, :tab ])
    assert_no_selector "#jump_panel:popover-open"
    assert_button "Search or jump to", focused: true

    click_on "Search or jump to"
    execute_script <<~JS
      [ ...document.querySelectorAll("#jump_panel :is(a[href], button, input:not([type=hidden]))") ].filter(it => it.getClientRects().length).at(-1).focus()
    JS
    page.send_keys(:tab)
    assert_no_selector "#jump_panel:popover-open"
    assert_no_selector "[inert]", visible: :all
    assert_button "Search or jump to", focused: true
  end

  test "a click on a menu item already in view leaves the page where it is, so the menu anchored to its button stays under the pointer" do
    with_thinker do
      visit new_chat_path
      find("#composer_models_trigger").click
      within("#composer_models") { click_on "More models" }

      assert_selector "#composer_costlier_models"
      assert_equal 0, evaluate_script("scrollY")
    end
  end

  test "an open menu stays under its button when the page refreshes behind it" do
    visit new_chat_path
    find("[popovertarget=user-menu]").click
    assert_selector "#user-menu:popover-open"

    execute_script "addEventListener('turbo:load', () => window.refreshed = true, { once: true })"
    deliver Turbo::StreamsChannel.turbo_stream_refresh_tag
    assert_eventually("The page never refreshed") { evaluate_script("window.refreshed") }

    assert_selector "#user-menu:popover-open"
    assert_eventually("The menu left its button") do
      evaluate_script(<<~JS)
        ((menu, button) => Math.abs(menu.right - button.right) < 1 && menu.top >= button.bottom)(
          document.getElementById("user-menu").getBoundingClientRect(), document.querySelector("[popovertarget=user-menu]").getBoundingClientRect())
      JS
    end
  end

  test "on a phone a menu in the jump panel opens over it and Escape puts focus back on the menu's button" do
    page.current_window.resize_to 390, 844
    chat = users(:amy_acme).chats.start("Refund policy", model: ChatModel.default_for(users(:amy_acme)))
    visit new_chat_path

    open_jump_panel_menu_of "Refund policy"
    assert_selector "##{dom_id(chat, :jump_panel_menu)}:popover-open"
    assert_no_horizontal_scroll

    page.send_keys(:escape)
    assert_selector "#jump_panel:popover-open"
    assert_selector "[popovertarget=#{dom_id(chat, :jump_panel_menu)}]:focus"
  end

  test "on a wide screen Tab carries on past the chat's docked panel both ways" do
    amy = users(:amy_acme)
    chat = amy.chats.start("Refund policy", model: ChatModel.default_for(amy))
    visit chat_path(chat)
    click_on "Show side chats and details"
    assert_button "Hide the panel", focused: true
    assert_selector "#chat_panel_details turbo-frame[complete]", visible: :all

    page.send_keys([ :shift, :tab ])
    assert_selector ":focus"
    assert_no_selector "#chat_panel :focus"

    find_all("#chat_panel button, #chat_panel a[href]").last.send_keys(:tab)
    assert_no_selector "#chat_panel :focus"
  end
end
