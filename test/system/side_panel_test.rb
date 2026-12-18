require "application_system_test_case"

class SidePanelTest < ApplicationSystemTestCase
  setup do
    within_account accounts(:globex)
    sign_in_as identities(:dana)
  end

  test "beside a chat the panel stays closed until opened, then shows the chat's details and reaches the reply box's controls" do
    chat = chats(:greeting)
    page.current_window.resize_to 1440, 900
    visit chat_path(chat)

    assert_no_selector "#chat_panel", visible: true
    click_on "Show side chats and details"
    within("#chat_panel") do
      assert_selector "[role=tab][aria-selected=true]", text: "Details"
      assert_selector "dd", text: "None, so only you can see it"
      assert_selector "dd", text: "Sample Model"
      assert_selector "dd", text: "Nothing saved"
      assert_text "used 0 credits"
    end
    assert_button "Hide the panel", focused: true

    click_on "Hide the panel"
    assert_no_selector "#chat_panel", visible: true
    assert_selector "button[aria-expanded=false]:focus", text: "Details"

    send_keys "]"
    assert_selector "#chat_panel", visible: true
    assert_selector "button[aria-controls=chat_panel][aria-expanded=true]", text: "Details", visible: :all

    visit chat_path(chat)
    assert_selector "#chat_panel", visible: true
    within("#chat_panel") { find(:xpath, ".//dt[.='Model']/following-sibling::dd[1]").click_on "Change" }
    assert_selector "#composer_models:popover-open"
  end

  test "on a phone the panel rises from the bottom over the chat, and goes back down to the bar's button" do
    chat = chats(:greeting)
    page.current_window.resize_to 390, 844
    visit chat_path(chat)

    click_on "Show side chats and details"
    assert_selector "#chat_panel:popover-open", text: "Sample Model"
    assert_no_button "Hide the panel"
    assert_eventually("The panel doesn't rise to cover the chat") do
      panel = find("#chat_panel")
      panel.evaluate_script("this.getAnimations().length").zero? &&
        panel.evaluate_script("(({ top, bottom }) => Math.round(bottom) === innerHeight && top < innerHeight / 4)(this.getBoundingClientRect())")
    end

    within("#chat_panel") { click_on "Close" }
    assert_no_selector "#chat_panel:popover-open"
    assert_button "Show side chats and details", focused: true

    find("body").send_keys("]")
    assert_selector "#chat_panel:popover-open"
    find("#chat_panel [role=tab][aria-selected=true]").send_keys(:escape)
    assert_no_selector "#chat_panel:popover-open"
    assert_no_horizontal_scroll
  end

  test "a side chat asks about the chat in the panel, keeps out of it, and waits in the panel's list" do
    chat = chats(:greeting)
    page.current_window.resize_to 1440, 900
    visit chat_path(chat)
    click_on "Show side chats and details"
    click_on "Side chats"

    within("#chat_panel") do
      assert_no_button "Back to side chats"
      within_frame(find("iframe[title='Side chat']")) do
        assert_no_selector "header.bar"
        find_field("Message").send_keys("Which line is the biggest?", :enter)
        assert_selector ".message--user", text: "Which line is the biggest?"
      end
      assert_selector "h2", text: "Which line is the biggest?"
      assert_link "Open in full page", href: chat_path(chat.side_chats.sole)

      click_on "Back to side chats"
      assert_link "Which line is the biggest?"
      click_on "New side chat"
      assert_button "Back to side chats"
      within_frame(find("iframe[title='Side chat']")) { assert_field "Message", placeholder: "Ask about this chat" }
    end

    assert_equal 2, chat.messages.count
    assert_no_selector "#jump_panel a", text: "Which line is the biggest?"
  end
end
