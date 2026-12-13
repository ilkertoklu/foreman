require "application_system_test_case"

class KeyboardShortcutsTest < ApplicationSystemTestCase
  setup do
    within_account accounts(:acme)
    @amy = users(:amy_acme)
    sign_in_as identities(:amy)
  end

  test "? lists the shortcuts and closes the list again, and the person menu opens it too" do
    visit chats_path

    page.send_keys("?")
    within("dialog#keyboard_shortcuts[open]") do
      assert_selector "h2", text: "Keyboard shortcuts"
      assert_selector ".shortcuts__row", text: /\ASearch or jump to\s*(⌘|Ctrl)\s*K\s*or\s*\/\z/
      assert_selector ".shortcuts__heading", text: "IN SEARCH OR JUMP TO"
      assert_no_text(/sidebar/i)
      assert_selector ".shortcuts__row", text: /Decisions\s*G\s*D/
      assert_selector ".shortcuts__row", text: /\AApprove\s*A\z/
      assert_selector ".shortcuts__row", text: /\ADeny\s*D\z/
      assert_selector ".shortcuts__row", text: /\AAllow for this chat\s*(⇧|Shift)\s*A\z/
      assert_selector ".shortcuts__row", text: /\AEdit the draft\s*E\z/
      assert_selector ".shortcuts__row", text: /\AWhy am I being asked\?\s*W\z/
      assert_text "Single-key shortcuts work outside text fields."
    end

    page.send_keys("?")
    assert_no_selector "dialog#keyboard_shortcuts[open]"

    find("[popovertarget=user-menu]").click
    click_on "Keyboard shortcuts"
    assert_selector "dialog#keyboard_shortcuts[open]"
  end

  test "g and a letter go to a page" do
    visit chats_path

    { "d" => decisions_path, "a" => agents_path, "p" => projects_path, "c" => chats_path }.each do |letter, path|
      find("body").send_keys("g", letter)
      assert_current_path path
      assert_selector "nav[aria-label='Main menu'] a[aria-current=page][href='#{path}']"
      wait_until_every_controller_connects
    end

    find("body").send_keys("g", ",")
    assert_current_path profile_path
  end

  test "a g pressed while the page is replaced still waits for its letter" do
    visit chats_path

    find("body").send_keys("g")
    page.execute_script("const shell = document.querySelector('.desk'); shell.replaceWith(shell.cloneNode(true))")
    wait_until_every_controller_connects
    find("body").send_keys(",")
    assert_current_path profile_path
  end

  test "single keys start work outside a text field, and while typing only the Alt chords do" do
    visit chats_path

    page.send_keys("a")
    assert_selector "h1", text: "What should your agent do?"
    wait_until_every_controller_connects
    find("#{REPLY_BOX}:focus").send_keys(:escape)

    page.send_keys("n")
    assert_current_path new_chat_path
    wait_until_every_controller_connects
    composer = find(REPLY_BOX)
    composer.send_keys("n")
    assert_equal "n", composer.value
    assert_current_path new_chat_path

    composer.send_keys([ :alt, "a" ])
    assert_selector "h1", text: "What should your agent do?"
  end

  test "Escape leaves the reply box so single keys work, and C brings the cursor back" do
    chat = @amy.chats.start("Return policy", model: ChatModel.default_for(@amy)).tap { respond(it) }
    visit chat_path(chat)
    composer = find("#{REPLY_BOX}:focus")

    composer.send_keys(:escape)
    assert_no_selector "#{REPLY_BOX}:focus"

    page.send_keys("c")
    assert_selector "#{REPLY_BOX}:focus"
  end

  test "J and K open the jump panel and walk it, the dot opens a row's menu, and Alt with an arrow opens a chat" do
    [ "Late invoices", "Return policy" ].each { @amy.chats.start(it, model: ChatModel.default_for(@amy)) }
    visit chats_path

    page.send_keys("j")
    assert_selector "#jump_panel:popover-open"
    rows = all("#jump_panel .jump-panel__content a.jump-panel__item").map(&:text)
    assert_selector "#jump_panel a.jump-panel__item:focus", exact_text: rows.first
    page.send_keys("j")
    assert_selector "#jump_panel a.jump-panel__item:focus", exact_text: rows.second
    page.send_keys("k")
    assert_selector "#jump_panel a.jump-panel__item:focus", exact_text: rows.first

    find("#jump_panel a.jump-panel__item", exact_text: "Return policy").execute_script("this.focus()")
    page.send_keys(".")
    assert_selector "#jump_panel .menu:popover-open"
    page.send_keys(:escape)
    assert_no_selector "#jump_panel .menu:popover-open"
    assert_selector "#jump_panel .jump-panel__action:focus"
    page.send_keys(:escape)
    assert_no_selector "#jump_panel:popover-open"
    assert_button "Search or jump to", focused: true

    chats = all("#jump_panel a.jump-panel__item[id^='jump_panel_chat_']", visible: :all).map { URI(it[:href]).path }.uniq
    page.send_keys([ :alt, :down ])
    assert_current_path chats.first
    wait_until_every_controller_connects
    page.send_keys(:escape, [ :alt, :down ])
    assert_current_path chats.second
    wait_until_every_controller_connects
    page.send_keys(:escape, [ :alt, :up ])
    assert_current_path chats.first
  end

  test "in Decisions, J and K move through the queue and g c still leaves for Chats" do
    connect_fake_tools(@amy)
    [ "Open ticket", "Open another ticket" ].each do |title|
      chat = @amy.chats.start(title, model: ChatModel.default_for(@amy), permission_mode: "ask")
      stub_replies tool_call(:fake_tools_create_ticket, title: "New", body: "Note"), "OK."
      respond(chat)
    end
    first, second = @amy.pending_decisions.to_a

    visit decisions_path
    assert_selector ".decision-row[aria-current=true]", text: "Open ticket"

    page.send_keys("j")
    assert_current_path decisions_path(selected: second.id)
    assert_selector ".decision-row[aria-current=true]", text: "Open another ticket"
    page.send_keys("k")
    assert_current_path decisions_path(selected: first.id)
    assert_selector ".decision-row[aria-current=true]", text: "Open ticket"

    page.send_keys("g", "c")
    assert_selector "h1", text: "Chats"
  end

  test "turned off on the profile, single keys stop at once, Alt chords still work and the list shows only those" do
    visit edit_profile_path

    find("label", text: "Single-key shortcuts").click
    assert_selector "#preferences .settings__status", text: "Saved"
    assert_selector "#keyboard_shortcuts_overlay[data-single-keys=false]", visible: :all

    page.send_keys("n")
    page.send_keys("g", "d")
    assert_current_path edit_profile_path

    find("[popovertarget=user-menu]").click
    click_on "Keyboard shortcuts"
    within("dialog#keyboard_shortcuts[open]") do
      assert_selector ".shortcuts__row", text: /New chat\s*(⌥|Alt)\s*N\z/
      assert_no_selector ".shortcuts__heading", exact_text: "GO TO"
      assert_no_selector ".shortcuts__row", text: "Skip"
      assert_no_selector ".shortcuts__row", text: "Deny"
      assert_no_selector ".shortcuts__row", text: "Why am I being asked?"
      assert_text "You’ve turned single-key shortcuts off"
      page.send_keys(:escape)
    end
    assert_no_selector "dialog#keyboard_shortcuts[open]"

    page.send_keys([ :alt, "n" ])
    assert_current_path new_chat_path
  end
end
