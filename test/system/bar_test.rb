require "application_system_test_case"

class BarTest < ApplicationSystemTestCase
  setup do
    within_account accounts(:acme)
    @amy = users(:amy_acme)
    sign_in_as identities(:amy)
  end

  test "with nothing waiting Decisions shows no count and says so to a screen reader, and the count comes and goes as decisions do" do
    within_account accounts(:globex)
    dana = users(:dana_globex)
    sign_in_as identities(:dana)
    visit new_chat_path
    within("nav[aria-label='Main menu']") { assert_selector "mark", text: "3 decisions waiting", normalize_ws: true }
    assert_link "Decisions 3 decisions waiting"

    dana.pending_decisions.each { it.message.chat.decide it, approved: false }
    deliver Decision.count_stream_for(dana)
    within("nav[aria-label='Main menu']") do
      assert_selector ".decisions-count--none", text: "None waiting", visible: :all
      assert_no_selector "mark.decisions-count"
    end
    assert_link "Decisions None waiting"

    stub_replies tool_call(:fake_tools_create_ticket, title: "Open one more ticket", body: "Note"), "OK."
    respond agents(:weekly_report).run_later
    deliver Decision.count_stream_for(dana)
    within("nav[aria-label='Main menu']") { assert_selector "mark", text: "1 decision waiting", normalize_ws: true }
    assert_link "Decisions 1 decision waiting"
  end

  test "the browser's bar takes the paper of each place the bar's links lead to, without reloading the page" do
    visit chats_path
    page.execute_script "window.notReloaded = true"
    assert_equal Palette.background("chats", "light"), browser_bar_colour

    { "Decisions" => "decisions", "Agents" => "agents", "Projects" => "projects" }.each do |name, place|
      within("nav[aria-label='Main menu']") { click_on name }
      assert_selector "body.place--#{place}"
      assert_equal Palette.background(place, "light"), browser_bar_colour
    end
    assert page.evaluate_script("window.notReloaded")
  end

  test "on a phone the brand, the search and the person share the top row and the places take a row of their own" do
    page.current_window.resize_to 390, 844
    visit new_chat_path

    brand, places, jump = [ ".bar__brand", ".bar__places", ".bar__jump" ].map { find(it).evaluate_script("this.getBoundingClientRect().top") }
    assert_in_delta brand, jump, 16
    assert_operator places, :>, jump + 24
    assert_equal "auto", find(".bar__places").evaluate_script("getComputedStyle(this).overflowX")
    assert_no_horizontal_scroll

    click_on "Search or jump to"
    assert_selector "#jump_panel:popover-open .jump-panel__search-input:focus"
  end

  test "the search button keeps its name for a screen reader at every width, its words shown or not" do
    [ [ 390, 844 ], [ 1440, 900 ] ].each do |width, height|
      page.current_window.resize_to width, height
      visit new_chat_path

      assert_equal "Search or jump to", accessible_name(find("button[popovertarget=jump_panel]"))
    end
  end

  test "the person's menu opens settings, help and the accounts, each opening its own page, and signs out" do
    accounts(:globex).users.create!(identity: identities(:amy), name: "Amy Young")
    visit new_chat_path

    open_person_menu
    within("#user-menu") do
      assert_text @amy.name
      assert_text "ACCOUNTS"
      assert_selector "a[aria-current=true]", text: accounts(:acme).name
      assert_link "Help and support", href: /\Amailto:#{Regexp.escape(Rails.application.config.x.support_email)}/
      assert_link "New account"
      assert_button "Sign out"
      click_on "Settings"
    end
    assert_current_path profile_path

    open_person_menu
    within("#user-menu") { click_on accounts(:globex).name }
    assert_current_path project_path(accounts(:globex).hq, script_name: accounts(:globex).slug)
    assert_selector "[popovertarget=user-menu][aria-label*='#{accounts(:globex).name}']"

    open_person_menu
    within("#user-menu") { click_on accounts(:acme).name }
    assert_current_path project_path(accounts(:acme).hq, script_name: accounts(:acme).slug)
    assert_selector ".jump-panel__item--project[aria-current=page]", text: accounts(:acme).name, visible: :all

    open_person_menu
    within("#user-menu") { click_on "Sign out" }
    assert_current_path new_session_path(script_name: "")
  end

  test "a renamed account shows its new name in the person's menu without a reload" do
    accounts(:globex).users.create!(identity: identities(:amy), name: "Amy Young")
    visit new_chat_path
    assert_selector "turbo-cable-stream-source[channel=NavigationNamesChannel][connected]", visible: :all

    accounts(:acme).update!(name: "Atlas Grocers")
    accounts(:globex).update!(name: "Globex New")

    assert_selector ".jump-panel__item--project[href='#{project_path(projects(:acme_hq))}']", text: "Atlas Grocers", visible: :all
    open_person_menu
    within("#user-menu") do
      assert_selector ".bar__who [data-account-name]", text: "Atlas Grocers"
      assert_selector "a[aria-current=true][title='Atlas Grocers'] .bar__account-mark", text: "AG"
      assert_selector "a[title='Globex New']:not([aria-current]) .bar__account-mark", text: "GN"
    end
  end

  test "a new account from the person's menu asks only its name and keeps the person's own" do
    visit new_chat_path

    open_person_menu
    within("#user-menu") { click_on "New account" }
    assert_no_field "Your name"
    fill_in "Account name", with: "Initech"
    click_on "Open the account"

    assert_selector "h1", text: "What kind of work do you do?"
    assert_equal @amy.name, Account.find_by!(name: "Initech").users.sole.name
  end

  test "Escape from the person's menu puts focus back on its button, and a click elsewhere leaves focus where it went" do
    visit new_chat_path

    find("[popovertarget=user-menu]").click
    assert_selector "#user-menu:popover-open:focus"
    page.send_keys(:escape)
    assert_selector "[popovertarget=user-menu]:focus"

    find("[popovertarget=user-menu]").click
    find_field("Message").click
    assert_no_selector "#user-menu:popover-open"
    assert_selector "textarea:focus"
  end

  test "a menu opened from the keyboard under a resting pointer starts on its first item" do
    page.current_window.resize_to 390, 844
    visit new_chat_path

    find("[popovertarget=user-menu]").send_keys(:enter)
    assert_selector "#user-menu .menu__item:focus"
  end

  test "Tab runs from the skip link through the bar into the page" do
    visit new_chat_path

    find(".bar__brand").send_keys([ :shift, :tab ])
    assert_selector ".skip-link:focus"

    find("[popovertarget=user-menu]").send_keys(:tab)
    assert_selector ".desk__page :focus"
  end

  test "the credit label opens the credit usage as a light popover, and Escape gives focus back" do
    @amy.account.update!(member_credit_budget: 200)
    spend 160
    visit new_chat_path

    find(".bar__credit-label").click
    within("#usage_panel:popover-open") do
      assert_selector "#usage_panel_title", text: "Credit usage"
      assert_text "No plan"
      within("#usage_limit_account") do
        assert_text "Account credits"
        assert_text "Doesn’t renew"
        assert_text "160 / 10,160 credits"
      end
      within("#usage_limit_budget.usage-limit--nearing") do
        assert_text "Your monthly limit"
        assert_text "80% used"
      end
      assert_link "Choose a plan", href: billing_path
      assert_link "Usage details"
    end
    assert_no_selector "dialog[open]"

    page.send_keys :escape
    assert_no_selector "#usage_panel:popover-open"
    assert_selector ".bar__credit-label:focus"
  end

  test "without a budget the label follows the account's credits and says when they are out" do
    spend 10
    accounts(:acme).credit_grants.update_all(remaining: 0)
    visit new_chat_path

    assert_credit_label "Out of credits", warning: "out"
    find(".bar__credit-label").click
    within("#usage_panel:popover-open") { assert_no_selector "#usage_limit_budget" }
  end

  test "an account with no plan and no credit says so calmly and offers the owner a plan" do
    accounts(:acme).credit_grants.update_all(remaining: 0)
    visit new_chat_path

    assert_credit_label "No plan"
    find(".bar__credit-label").click
    within("#usage_panel:popover-open") do
      assert_text "This account doesn’t have a plan or credits yet."
      assert_no_text "used"
      assert_link "Choose a plan", href: billing_path
    end
  end

  test "an agent's page opens at its top, its reply box further down left unfocused" do
    agent = agents(:daily_summary)
    agent.update!(project: projects(:budget), instructions: (1..6).map { |step| "Step #{step}: sort the open support tickets by priority and summarize them." }.join("\n\n"))
    10.times { agent.runs.create!(account: agent.account, creator: agent.creator, trigger: "manual", model: "fake-model", provider: "fake") }

    [ [ 390, 844 ], [ 1280, 800 ] ].each do |width, height|
      page.current_window.resize_to width, height
      visit agent_path(agent)
      assert_opened_at_the_top

      visit agents_path
      find("main a[href='#{agent_path(agent)}']", match: :first).click
      assert_current_path agent_path(agent)
      assert_opened_at_the_top
    end
  end

  test "a guest's bar keeps only Chats, and their menu the profile, help, accounts and sign-out" do
    sign_in_as identities(:customer)
    visit chats_path

    within("nav[aria-label='Main menu']") do
      assert_equal [ chats_path ], all("a").map { URI(it[:href]).path }
      assert_selector "a[aria-current=page]", text: "Chats"
    end
    assert_no_selector ".decisions-count", visible: :all
    assert_no_selector ".bar__credit-label"
    assert_button "Search or jump to"

    open_person_menu
    within("#user-menu") do
      assert_text "Guest"
      assert_link "Profile", href: profile_path
      assert_no_link "Settings"
      assert_no_button "Keyboard shortcuts"
      assert_link "Help and support"
      assert_button "Sign out"
    end
  end

  test "on a phone a guest's bar keeps Chats on the one row with the brand" do
    sign_in_as identities(:customer)
    page.current_window.resize_to 390, 844
    visit chats_path

    brand, places = [ ".bar__brand", ".bar__places" ].map { find(it).evaluate_script("this.getBoundingClientRect().top") }
    assert_in_delta brand, places, 16
    assert_no_horizontal_scroll
  end

  private
    def browser_bar_colour
      evaluate_script %(document.querySelector("meta[name=theme-color][media='(prefers-color-scheme: light)']").content)
    end

    def open_person_menu
      find("[popovertarget=user-menu]").click
      assert_selector "#user-menu:popover-open"
    end

    def spend(credits)
      accounts(:acme).credit_charges.create!(user: @amy, amount: credits)
    end

    def assert_credit_label(text, warning: nil)
      label = find(".bar .bar__credit-label", exact_text: text)
      assert_equal "bar__credit-label#{" bar__credit-label--#{warning}" if warning}", label[:class]
    end

    def assert_opened_at_the_top
      page.evaluate_async_script "requestAnimationFrame(() => requestAnimationFrame(arguments[0]))"
      assert_eventually("The page didn't open at its top") { evaluate_script("window.scrollY").zero? }
    end
end
