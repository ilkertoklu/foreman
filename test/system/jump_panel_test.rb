require "application_system_test_case"

class JumpPanelTest < ApplicationSystemTestCase
  setup do
    within_account accounts(:acme)
    @amy = users(:amy_acme)
    @chat = @amy.chats.start("Refund policy", model: ChatModel.default_for(@amy))
    @project_chat = @amy.chats.start("Budget draft", model: ChatModel.default_for(@amy), project: projects(:budget))
    sign_in_as identities(:amy)
  end

  test "the bar's button opens the panel on its search, and Escape empties the search before closing and handing focus back" do
    visit new_chat_path
    assert_no_selector "#jump_panel"

    click_on "Search or jump to"
    assert_selector "#jump_panel:popover-open[role=dialog][aria-modal=true]"
    assert_selector ".jump-panel__search-input:focus"
    assert_selector ".desk__page[inert]", visible: :all

    page.send_keys "refund"
    within("#jump_panel") { assert_no_link "Budget draft" }
    page.send_keys :escape
    assert_selector "#jump_panel:popover-open"
    assert_field "Search chats", with: ""
    within("#jump_panel") { assert_link "Budget draft" }

    page.send_keys :escape
    assert_no_selector "#jump_panel:popover-open"
    assert_button "Search or jump to", focused: true
    assert_no_selector "[inert]", visible: :all
  end

  test "Ctrl+K opens the search from a field and closes it again, giving the cursor back to the field" do
    visit new_chat_path
    find_field("Message").send_keys "Half written", [ :control, "k" ]
    assert_selector ".jump-panel__search-input:focus"

    page.send_keys [ :control, "k" ]
    assert_no_selector "#jump_panel:popover-open"
    assert_selector "#{REPLY_BOX}:focus"
    assert_field "Message", with: "Half written"
  end

  test "/ opens the search outside a field" do
    visit chats_path

    find("body").send_keys "/"
    assert_selector "#jump_panel:popover-open .jump-panel__search-input:focus"
    assert_field "Search chats", with: ""
  end

  test "the search narrows the list to what matches, projects too, and Enter opens the best match" do
    @amy.chats.start("Draft: refund", model: ChatModel.default_for(@amy))
    visit new_chat_path

    find("body").send_keys([ :control, "k" ])
    page.send_keys "refund"
    within("#jump_panel") do
      assert_link "Refund policy"
      assert_link "Draft: refund"
      assert_no_link "Budget draft"
      assert_no_selector ".jump-panel__project", text: projects(:budget).name
    end

    page.send_keys :enter
    assert_current_path chat_path(@chat)
  end

  test "a project whose name matches stays, and a search nothing matches says so and searches every chat on Enter" do
    visit new_chat_path
    open_jump_panel

    find(".jump-panel__search-input").send_keys projects(:budget).name
    within("#jump_panel") do
      assert_selector ".jump-panel__project", text: projects(:budget).name
      assert_no_link "Refund policy"
      assert_no_selector ".jump-panel__nothing"
    end

    find(".jump-panel__search-input").set("zzqqxx")
    within("#jump_panel") do
      assert_text "No chat, agent or project has this in its name."
      assert_no_selector ".jump-panel__project"
    end

    find(".jump-panel__search-input").send_keys :enter
    assert_selector "h1", text: "Chats"
    within("main") { assert_field "Search chats", with: "zzqqxx" }
  end

  test "↓ from the search goes to the best match, and typing on a row goes back into the search" do
    @amy.chats.start("New campaign", model: ChatModel.default_for(@amy), project: projects(:budget))
    @amy.chats.start("Campaign price", model: ChatModel.default_for(@amy))
    visit new_chat_path
    open_jump_panel

    page.send_keys "campaign", :down
    assert_selector "#jump_panel a.jump-panel__item:focus", exact_text: "Campaign price"

    page.send_keys " p"
    assert_selector ".jump-panel__search-input:focus"
    within("#jump_panel") { assert_field "Search chats", with: "campaign p" }
  end

  test "the arrows step from the search through the rows and back up to the search" do
    visit new_chat_path
    open_jump_panel
    rows = all("#jump_panel .jump-panel__content a.jump-panel__item").map(&:text)

    page.send_keys :down
    assert_selector "#jump_panel a.jump-panel__item:focus", exact_text: rows.first
    page.send_keys :down
    assert_selector "#jump_panel a.jump-panel__item:focus", exact_text: rows.second
    page.send_keys :up, :up
    assert_selector ".jump-panel__search-input:focus"
  end

  test "projects hold their chats, the rest wait under the recent ones, and a project closes and stays closed" do
    visit new_chat_path
    open_jump_panel

    within(".jump-panel__project", text: projects(:budget).name) { assert_link "Budget draft" }
    within("nav[aria-labelledby=jump_panel_recent]") do
      assert_link "Refund policy"
      assert_no_link "Budget draft"
      assert_link "See all by date", href: chats_path
    end

    within(".jump-panel__project", text: projects(:budget).name) { click_on "Hide" }
    within("#jump_panel") { assert_no_link "Budget draft" }

    visit chat_path(@chat)
    open_jump_panel
    assert_selector ".jump-panel__toggle[aria-expanded=false]", text: "Show"
    within("#jump_panel") { assert_no_link "Budget draft" }

    find(".jump-panel__search-input").send_keys "budget dr"
    within("#jump_panel") { assert_link "Budget draft" }
  end

  test "the tabs change only the list, keeping the panel open, the page, the draft in the reply box and the focus on the tabs" do
    visit chat_path(@chat)
    fill_in "Message", with: "A half-written reply"
    open_jump_panel

    find("label.jump-panel__view", text: "Agents").click
    assert_selector "#jump_panel_list_label", text: "RECENT"
    within("#jump_panel") { assert_link agents(:daily_summary).name }
    assert_current_path chat_path(@chat)

    find("label.jump-panel__view", text: "Chats").click
    within("nav[aria-labelledby=jump_panel_list_label]") { assert_link "Budget draft" }

    find("#jump_panel_view_chats", visible: :all).send_keys(:left)
    assert_selector "#jump_panel_list_label", text: "PROJECTS"
    within(".jump-panel__project", text: projects(:budget).name) { assert_link "Budget draft" }
    assert_selector "#jump_panel:popover-open #jump_panel_view_all:checked:focus", visible: :all
    assert_current_path chat_path(@chat)
    assert_field "Message", with: "A half-written reply"

    find("label.jump-panel__view", text: "Chats").click
    assert_selector "#jump_panel_list_label", text: "RECENT"
    visit new_chat_path
    assert_checked_field "jump_panel_view_chats", visible: :all
  end

  test "All changes the list on an empty Decisions page with something typed" do
    show_only_chats
    visit decisions_path
    assert_text "Nothing is waiting for you"
    fill_in "Message", with: "A task"

    open_jump_panel
    find("label.jump-panel__view", text: "All").click
    assert_selector "#jump_panel_list_label", text: "PROJECTS"
    assert_field "Message", with: "A task", visible: :all
  end

  test "All after the session has ended opens the sign-in page instead of emptying the list" do
    show_only_chats
    page.driver.browser.cookies.remove name: "session_token", url: current_url

    find("label.jump-panel__view", text: "All").click
    assert_selector "h1", text: "Sign in or create an account"
  end

  test "a chat's menu in the panel renames, pins and moves it, each form drawn by the server with what the chat has now" do
    visit new_chat_path

    open_jump_panel_menu_of "Refund policy"
    click_on "Rename"
    fill_in "Title", with: "Refund rules"
    click_on "Save"
    assert_no_selector "#jump_panel_dialog[open]"
    assert_selector "#jump_panel:popover-open"
    within("#jump_panel") { assert_link "Refund rules" }
    assert_equal "Refund rules", @chat.reload.title

    open_jump_panel_menu_of "Refund rules"
    click_on "Pin"
    assert_text "Pinned the chat."
    open_jump_panel
    within("nav[aria-labelledby=jump_panel_pinned]") { assert_link "Refund rules" }

    open_jump_panel_menu_of "Refund rules"
    click_on "Move to a project"
    select projects(:budget).name, from: "Project"
    click_on "Move"
    assert_text "Moved the chat to #{projects(:budget).name}"
    assert_equal projects(:budget), @chat.reload.project

    open_jump_panel_menu_of "Refund rules"
    click_on "Change project"
    assert_select "Project", selected: projects(:budget).name
    click_on "Cancel"
    assert_no_selector "#jump_panel_dialog[open]"
    assert_selector "#jump_panel:popover-open"
    assert_button "Edit", focused: true
  end

  test "Escape from a row's menu puts focus back on the menu's button and keeps the panel open" do
    visit new_chat_path

    open_jump_panel_menu_of "Refund policy"
    assert_selector "#jump_panel .menu:popover-open"
    page.send_keys :escape
    assert_no_selector "#jump_panel .menu:popover-open"
    assert_selector "#jump_panel:popover-open"
    assert_selector "#jump_panel .jump-panel__action:focus"
  end

  test "the page behind the panel stays out of reach when the person's own change from the panel refreshes it" do
    visit chat_path(@chat)
    open_jump_panel_menu_of "Refund policy"
    click_on "Pin"
    assert_text "Pinned the chat."

    assert_selector "#jump_panel:popover-open[role=dialog][aria-modal=true]"
    assert_selector ".desk__page[inert]", visible: :all
  end

  test "a row's menu stays under its button when the list it sits in arrives behind it" do
    agents(:daily_summary).pin_by(@amy)
    show_only_agents
    open_jump_panel
    page.execute_script(<<~JS)
      document.getElementById("jump_panel_list").addEventListener("turbo:before-frame-render", (event) => {
        event.preventDefault()
        window.showList = event.detail.resume
        document.documentElement.dataset.listHeld = ""
      }, { once: true })
    JS
    find("label.jump-panel__view", text: "All").click
    assert_selector "html[data-list-held]", visible: :all

    open_jump_panel_menu_of agents(:daily_summary).name
    page.execute_script("showList()")

    assert_selector "#jump_panel_list_label", text: "PROJECTS"
    assert_selector "#jump_panel .menu:popover-open"
    assert_eventually("The menu left its button") do
      page.evaluate_script(<<~JS)
        ((menu) => ((shown, button) => Math.abs(shown.right - button.right) < 1 && (shown.top >= button.bottom || shown.bottom <= button.top))(
          menu.getBoundingClientRect(), document.querySelector(`[popovertarget="${menu.id}"]`).getBoundingClientRect()))(
          document.querySelector("#jump_panel .menu:popover-open"))
      JS
    end
  end

  test "an agent's menu in the panel renames, moves and pauses it, and a refused name comes back in the dialog" do
    show_only_agents

    open_jump_panel_menu_of agents(:invoices).name
    click_on "Rename"
    fill_in "Name", with: " "
    click_on "Save"
    assert_selector "#jump_panel_dialog[open] .field__error"
    assert_field "Name", focused: true
    fill_in "Name", with: "Invoice summary"
    click_on "Save"
    assert_no_selector "#jump_panel_dialog[open]"
    within("#jump_panel") { assert_link "Invoice summary" }
    assert_equal "Invoice summary", agents(:invoices).reload.name

    open_jump_panel_menu_of "Invoice summary"
    click_on "Move to a project"
    select projects(:budget).name, from: "Project"
    click_on "Move"
    assert_text "Invoice summary moved to #{projects(:budget).name}"
    assert_equal projects(:budget), agents(:invoices).reload.project

    open_jump_panel_menu_of "Invoice summary"
    within("#jump_panel") { click_on "Pause" }
    assert_text "Invoice summary is paused"
    open_jump_panel
    within("#jump_panel") { assert_text "Paused" }
  end

  test "an agent pins to the top of the list like a chat and comes off again" do
    show_only_agents

    open_jump_panel_menu_of agents(:daily_summary).name
    click_on "Pin"
    assert_text "Pinned #{agents(:daily_summary).name}."
    open_jump_panel
    within("nav[aria-labelledby=jump_panel_pinned]") { assert_link agents(:daily_summary).name }
    within("nav[aria-labelledby=jump_panel_list_label]") { assert_no_link agents(:daily_summary).name }

    find("label.jump-panel__view", text: "All").click
    within("nav[aria-labelledby=jump_panel_pinned]") { assert_link agents(:daily_summary).name }

    open_jump_panel_menu_of agents(:daily_summary).name
    click_on "Unpin"
    assert_text "Unpinned"
    assert_no_selector "nav[aria-labelledby=jump_panel_pinned]", visible: :all
  end

  test "a project starts a new chat or a new agent that belongs to it" do
    visit new_chat_path
    open_jump_panel

    within(".jump-panel__project", text: projects(:budget).name) do
      assert_link "New chat", href: new_chat_path(project_id: projects(:budget).id)
      click_on "New agent"
    end
    assert_current_path agents_recipes_path(project_id: projects(:budget).id)
  end

  test "a project shows how many decisions wait for you inside it, open or closed" do
    connect_fake_tools(@amy)
    chat = @amy.chats.start("Open ticket", model: ChatModel.default_for(@amy), project: projects(:budget), permission_mode: "ask")
    stub_replies tool_call(:fake_tools_create_ticket, title: "New", body: "Note"), "OK."
    respond(chat)
    visit new_chat_path
    open_jump_panel

    within(".jump-panel__project", text: projects(:budget).name) do
      assert_selector "mark.jump-panel__waiting", text: "1 decision waiting"
      click_on "Hide"
      assert_selector "mark.jump-panel__waiting", text: "1 decision waiting"
    end
  end

  test "a project renamed by someone else shows its new name in a panel that is already open" do
    visit new_chat_path
    assert_selector "turbo-cable-stream-source[channel=NavigationNamesChannel][connected]", visible: :all
    open_jump_panel

    projects(:budget).update!(name: "2027 budget")

    assert_selector ".jump-panel__item--project[href='#{project_path(projects(:budget))}']", text: "2027 budget"
  end

  test "a renamed project's name changes in the credits of rows outside it too" do
    visit new_chat_path
    open_jump_panel
    find("label.jump-panel__view", text: "Chats").click
    within(".jump-panel__row", text: "Budget draft") { assert_selector ".jump-panel__credit", text: projects(:budget).name }
    assert_selector "turbo-cable-stream-source[channel=NavigationNamesChannel][connected]", visible: :all

    projects(:budget).update!(name: "2027 budget")

    within(".jump-panel__row", text: "Budget draft") { assert_selector ".jump-panel__credit", text: "2027 budget" }
  end

  test "a broadcast never takes the cursor back to the search after the person moved it" do
    visit chats_path
    open_jump_panel
    find(".jump-panel__search-input").click

    move_the_cursor_away_while_a_broadcast_lands
    assert_no_selector ".jump-panel__search-input:focus"
  end

  test "on a phone the panel spans the screen below the bar with rows a finger can hit" do
    page.current_window.resize_to 390, 844
    page.driver.browser.page.command("Emulation.setTouchEmulationEnabled", enabled: true, maxTouchPoints: 1)
    visit new_chat_path

    open_jump_panel
    assert_selector ".jump-panel__search-input:focus"
    screen, width, row = evaluate_script(<<~JS)
      (() => {
        const screen = document.body.appendChild(Object.assign(document.createElement("div"), { style: "position: fixed; inset: 0" }))
        const width = screen.getBoundingClientRect().width
        screen.remove()
        return [ width, document.querySelector("#jump_panel").getBoundingClientRect().width, document.querySelector("#jump_panel .jump-panel__item").getBoundingClientRect().height ]
      })()
    JS
    assert_operator width, :>=, screen - 32
    assert_operator row.round, :>=, 44
    assert_no_horizontal_scroll
  end

  test "a guest's panel lists only the chats shared with them and filters them as they type" do
    shown = @amy.chats.start("Budget", model: ChatModel.default_for(@amy), project: projects(:budget))
    shown.show_to_guests
    other = @amy.chats.start("Contract", model: ChatModel.default_for(@amy), project: projects(:budget))
    other.show_to_guests
    sign_in_as identities(:customer)
    visit chats_path

    find("body").send_keys [ :control, "k" ]
    within("#jump_panel:popover-open") do
      assert_selector ".jump-panel__label", text: "SHARED WITH YOU"
      assert_link "Budget"
      assert_link "Contract"
      assert_no_link "Refund policy"
      assert_no_selector ".jump-panel__views"
    end
    assert_selector ".jump-panel__search-input:focus"

    page.send_keys "contr"
    within("#jump_panel") do
      assert_link "Contract"
      assert_no_link "Budget"
    end
  end

  private
    def show_only_chats
      visit new_chat_path
      open_jump_panel
      find("label.jump-panel__view", text: "Chats").click
      assert_selector "#jump_panel_list_label", text: "RECENT"
    end

    def show_only_agents
      visit new_chat_path
      open_jump_panel
      find("label.jump-panel__view", text: "Agents").click
      assert_selector "#jump_panel_list_label", text: "RECENT"
      page.send_keys :escape
    end
end
