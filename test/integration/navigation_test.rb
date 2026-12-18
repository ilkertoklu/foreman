require "test_helper"

class NavigationTest < ActionDispatch::IntegrationTest
  setup { within_account accounts(:acme) }

  test "owners and members see the same places in the bar: decisions, chats, agents and projects" do
    [ identities(:amy), identities(:mike) ].each do |identity|
      sign_in_as identity
      get new_chat_path

      assert_equal [ decisions_path, chats_path, agents_path, projects_path ], css_select("header.bar nav[aria-label='Main menu'] a").map { it["href"] }, identity.email_address
      assert_select "header.bar button[popovertarget=jump_panel]", text: /Search or jump to/
      assert_select "#user-menu a[href=?]", profile_path, text: /\ASettings\b/, count: 1
    end
  end

  test "every page refreshes in place: changes morph in and the scroll stays" do
    sign_in_as identities(:amy)

    [ new_chat_path, decisions_path, agents_path, edit_profile_path ].each do |path|
      get path

      assert_select "head meta[name=turbo-refresh-method][content=morph]", 1, path
      assert_select "head meta[name=turbo-refresh-scroll][content=preserve]", 1, path
    end
  end

  test "the bar marks the place you are in, and a chat under the place it lives in, its paper tinted like that place" do
    amy = users(:amy_acme)
    agent = agents(:daily_summary)
    agent_chat = agent.runs.create!(account: agent.account, creator: amy, trigger: "manual", model: "fake-model", provider: "fake")
    project_chat = amy.chats.start("Budget draft", model: ChatModel.default_for(amy), project: projects(:budget))
    own_chat = amy.chats.start("Refund policy", model: ChatModel.default_for(amy))
    sign_in_as identities(:amy)

    { decisions_path => [ "Decisions", "decisions" ], chats_path => [ "Chats", "chats" ], agents_path => [ "Agents", "agents" ], projects_path => [ "Projects", "projects" ],
      chat_path(agent_chat) => [ "Agents", "agents" ], agent_path(agent) => [ "Agents", "agents" ], project_path(projects(:budget)) => [ "Projects", "projects" ],
      chat_path(project_chat) => [ "Projects", "projects" ], chat_path(own_chat) => [ "Chats", "chats" ] }.each do |path, (name, place)|
      get path
      assert_select "nav[aria-label='Main menu'] a[aria-current=page]", { count: 1, text: /\A#{name}/ }, path
      assert_select "body.place--#{place}", 1, path
    end
    [ agent_chat, project_chat, own_chat ].zip(%w[ Agents Projects Chats ]).each do |chat, name|
      get chat_path(chat)
      assert_select ".crumbs__sheet", text: name
    end

    get new_chat_path
    assert_select "nav[aria-label='Main menu'] a[aria-current=page]", count: 0
    assert_select "body.place--home", 1

    [ profile_path, profile_security_path ].each do |path|
      get path
      assert_select "#user-menu a[aria-current=page]", { count: 1, text: /\ASettings\b/ }, path
      assert_select "body.place--settings", 1, path
    end
  end

  test "the bar says in words how many credits are left, and warns only when they run low or out" do
    accounts(:acme).update!(member_credit_budget: 100)
    sign_in_as identities(:amy)

    [ [ 50, "50 credits left", nil ], [ 45, "5 credits left", "low" ], [ 5, "Monthly limit reached", "out" ] ].each do |spent, words, warning|
      accounts(:acme).credit_charges.create!(user: users(:amy_acme), amount: spent)
      get new_chat_path
      assert_equal [ [ words, [ "bar__credit-label", *("bar__credit-label--#{warning}" if warning) ] ] ],
        css_select("header.bar .bar__credit-label").map { [ it.text.squish, it["class"].split ] }
    end
  end

  test "the jump panel lists projects, chats or agents, and remembers which" do
    sign_in_as identities(:mike)

    get new_chat_path
    assert_select "#jump_panel input[name=jump_panel_view]", 3
    assert_select "#jump_panel input[name=jump_panel_view][checked]", count: 1 do |input|
      assert_equal "all", input.attr("value").value
    end
    assert_select "#jump_panel_list_label", "Projects"

    cookies[:sidebar_view] = "agents"
    get new_chat_path
    assert_select "#jump_panel_view_agents[checked]"
    assert_select "#jump_panel_list_label", "Recent"
  end

  test "the jump panel's list reloads on its own, marking the page it sits beside, while frames of a page get only the page's content" do
    sign_in_as identities(:mike)
    project = projects(:budget)

    get jump_panel_path(from: project_path(project)), headers: { "Turbo-Frame" => "jump_panel_list" }
    assert_select "#jump_panel", count: 0
    assert_select "turbo-frame#jump_panel_list #jump_panel_list_label", "Projects"
    assert_select "turbo-frame#jump_panel_list a[aria-current=page]", count: 1 do |link|
      assert_equal project_path(project), link.attr("href").value
    end

    get new_chat_path, headers: { "Turbo-Frame" => "jump_panel_list" }
    assert_select "#jump_panel", count: 0
  end

  test "chats, projects and agents list on their own, with no tabs between them" do
    sign_in_as identities(:mike)

    [ chats_path, projects_path, agents_path ].each do |path|
      get path
      assert_select "main nav.tabs", count: 0
    end
  end

  test "the open chat is lit in the jump panel" do
    sign_in_as identities(:amy)
    chat = users(:amy_acme).chats.start("Refund policy", model: ChatModel.default_for(users(:amy_acme)))

    get chat_path(chat)
    assert_select "##{dom_id(chat, :jump_panel)}[aria-current=page]"
  end

  test "every settings page lies on the table of contents, with the others at its foot" do
    sign_in_as identities(:mike)

    { profile_security_path => "Security", connections_path => "Connections", profile_assistant_path => "Assistant" }.each do |path, page|
      get path
      assert_select "#user-menu a[aria-current=page]", count: 1, text: /\ASettings\b/
      assert_select ".crumbs a[href=?]", profile_path, "Settings"
      assert_select "h1", page
      assert_select "nav[aria-label=Settings] [aria-current=page]", count: 1, text: page
      assert_select "nav[aria-label=Settings] a[href=?]", edit_account_path, count: 0
    end
  end

  test "an owner's settings add the account's own pages under the account's name" do
    sign_in_as identities(:amy)

    { edit_account_path => "Account", account_apps_path => "Apps", billing_path => "Billing" }.each do |path, page|
      get path
      assert_select "h1", page
      assert_select "#user-menu a[aria-current=page]", count: 1, text: /\ASettings\b/
      assert_select "nav[aria-label=Settings] [aria-current=page]", count: 1, text: page
      assert_select "nav[aria-label=Settings] .settings-pages__label", accounts(:acme).name
    end
  end

  test "a project the person closed is drawn closed, so the panel never folds it after it opens" do
    sign_in_as identities(:amy)
    rows = dom_id(projects(:budget), :jump_panel_rows)

    get new_chat_path
    assert_select ".jump-panel__toggle[aria-controls=?][aria-expanded=true]", rows
    assert_select "##{rows}:not([hidden])"

    cookies[:sidebar_closed_projects] = projects(:budget).id.to_s
    get new_chat_path
    assert_select ".jump-panel__toggle[aria-controls=?][aria-expanded=false]", rows
    assert_select "##{rows}[hidden]"
  end

  test "shortcut keys are drawn for the keyboard the browser says it has" do
    sign_in_as identities(:amy)

    get new_chat_path, headers: { "User-Agent" => "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_0) AppleWebKit/605.1.15" }
    assert_select ".bar__keys kbd", text: "⌘"
    assert_select ".composer__shortcut kbd", text: "⌘"

    get new_chat_path, headers: { "User-Agent" => "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36" }
    assert_select ".bar__keys kbd", text: "Ctrl"
    assert_select ".composer__shortcut kbd", text: "Ctrl"
    assert_select ".shortcuts kbd", text: "⌘", count: 0
  end

  test "each chat in the jump panel can be found by its own id" do
    sign_in_as identities(:amy)
    chat = users(:amy_acme).chats.start("Refund policy", model: ChatModel.default_for(users(:amy_acme)))

    get new_chat_path
    assert_select "##{dom_id(chat, :jump_panel)}[href=?]", chat_path(chat)
  end

  test "the page's h1 is the first heading, before anything the bar or the jump panel holds" do
    chat = users(:amy_acme).chats.start("Refund policy", model: ChatModel.default_for(users(:amy_acme)))
    chat.update!(pinned_at: Time.current)
    users(:amy_acme).chats.start("Sales summary", model: ChatModel.default_for(users(:amy_acme)))

    [ identities(:amy), identities(:mike) ].each do |identity|
      sign_in_as identity
      [ chats_path, profile_path ].each do |path|
        get path
        assert_equal "h1", first_heading_outside_dialogs, "#{identity.email_address} #{path}"
        assert_select "#jump_panel h1, #jump_panel h2, #jump_panel h3, #jump_panel h4, #jump_panel h5, #jump_panel h6", count: 0
      end
    end

    sign_in_as identities(:amy)
    get chats_path
    assert_select "nav[aria-labelledby=jump_panel_pinned] .jump-panel__item", "Refund policy"
    assert_select "#jump_panel_pinned.jump-panel__label", "Pinned"
  end

  test "a guest's bar and panel keep only the chats shown to them" do
    guest = users(:customer_acme)
    shown = users(:amy_acme).chats.start("Budget", model: ChatModel.default_for(users(:amy_acme)), project: projects(:budget))
    shown.show_to_guests
    sign_in_as guest.identity

    get chats_path
    assert_select "nav[aria-label='Main menu'] a", count: 1, text: "Chats"
    assert_select "a[href=?]", profile_path, text: /Profile/
    assert_select "nav.tabs, nav[aria-label=Settings]", count: 0
    assert_select "#user-menu a[href=?][aria-current=true]", root_path, text: /#{accounts(:acme).name}/
    assert_select "#account-menu", count: 0

    get profile_path
    assert_select "nav[aria-label=Settings]", count: 0
    assert_equal "h1", first_heading_outside_dialogs
    assert_select "#jump_panel h1, #jump_panel h2, #jump_panel h3, #jump_panel h4, #jump_panel h5, #jump_panel h6", count: 0
    assert_select "#jump_panel_shown.jump-panel__label", "Shared with you"
  end

  private
    def first_heading_outside_dialogs
      css_select("h1, h2, h3, h4, h5, h6").find { it.ancestors("dialog").none? }.name
    end
end
