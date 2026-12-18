require "test_helper"

class UsersControllerTest < ActionDispatch::IntegrationTest
  setup { within_account accounts(:acme) }

  test "index lists the account's members only" do
    sign_in_as identities(:mike)

    get users_path

    assert_response :success
    assert_select "#members .settings__row-title", text: "Amy Young"
    assert_select "#members .settings__row-title", text: /Mike Davis · you/
    assert_select ".settings__row-title", text: /Zoe King/, count: 0
    assert_select "#join_url", count: 0
  end

  test "the page ends with the projects the person can see, those they're on marked and their settings a click away for those who run them" do
    projects(:budget).update!(creator: users(:amy_acme), all_access: false)
    sign_in_as identities(:mike)

    get users_path
    assert_select "#projects .settings__row-title a[href=?]", project_path(projects(:budget)), count: 0

    projects(:budget).accesses.create!(user: users(:mike_acme))
    get users_path
    assert_select "##{ActionView::RecordIdentifier.dom_id(projects(:budget), :settings)}" do
      assert_select ".settings__row-title a[href=?]", project_path(projects(:budget)), projects(:budget).name
      assert_select ".settings__row-note", "Only people who are invited · started by Amy Young · you’re in it"
      assert_select ".agent-status", count: 0
      assert_select "a[href=?]", edit_project_path(projects(:budget)), count: 0
    end

    sign_in_as identities(:amy)
    get users_path
    assert_select "##{ActionView::RecordIdentifier.dom_id(projects(:budget), :settings)} a[href=?][aria-label=?]", edit_project_path(projects(:budget)), "Settings for #{projects(:budget).name}"
  end

  test "members reach the settings they can see from the foot of the page, and the table of contents behind it" do
    sign_in_as identities(:mike)

    get users_path

    assert_select "#user-menu a[href=?][aria-current=page]", profile_path, text: /\ASettings\b/
    assert_select ".crumbs a[href=?]", profile_path, "Settings"
    assert_select "nav[aria-label=Settings] a", count: 5
    assert_select "nav[aria-label=Settings] [aria-current=page]", "People"
  end

  test "owners reach every setting from the foot of the page" do
    sign_in_as identities(:amy)

    get users_path

    assert_select "#user-menu a[href=?]", profile_path, text: /\ASettings\b/
    assert_select "nav[aria-label=Settings] a", count: 8
    assert_select "nav[aria-label=Settings] a[href=?]", billing_path
    assert_select "nav[aria-label=Settings] a[href=?]", account_apps_path, text: "Apps"
  end

  test "owners see the join link and can remove members" do
    sign_in_as identities(:amy)

    get users_path
    assert_select "#join_url[value=?]", join_url(accounts(:acme).join_code, script_name: "")
    assert_select "##{ActionView::RecordIdentifier.dom_id(users(:mike_acme))} .settings__row-actions button[aria-label=?]", "Actions for Mike Davis"

    delete user_path(users(:mike_acme))
    assert_redirected_to users_path
    assert_equal "Removed Mike Davis from the account, paused their agents and renewed the join link.", flash[:notice]
    assert users(:mike_acme).reload.deactivated?

    get users_path
    assert_select ".settings__row-title", text: /Mike/, count: 0
  end

  test "a removed member's shared chats stay readable, and the account is no longer theirs to open" do
    mike = users(:mike_acme)
    shared = mike.chats.start("Budget line items", model: ChatModel.default_for(mike), project: projects(:budget))

    sign_in_as identities(:amy)
    delete user_path(mike)

    get chat_path(shared)
    assert_response :success
    assert_select ".badge", "Read-only"

    sign_in_as identities(:mike)
    get chats_path
    assert_response :not_found
  end

  test "owners can't be removed" do
    sign_in_as identities(:amy)

    delete user_path(users(:amy_acme))
    assert_response :forbidden
    assert_not users(:amy_acme).reload.deactivated?

    users(:mike_acme).owner!
    delete user_path(users(:mike_acme))
    assert_response :forbidden
    assert_not users(:mike_acme).reload.deactivated?
  end

  test "members can't remove anyone" do
    sign_in_as identities(:mike)

    delete user_path(users(:amy_acme))
    assert_response :forbidden
  end

  test "a member can leave the account" do
    sign_in_as identities(:mike)

    get users_path
    assert_select "form[action=?] button", user_path(users(:mike_acme)), text: "Leave the account"

    delete user_path(users(:mike_acme))

    assert_redirected_to session_menu_url(script_name: "")
    assert users(:mike_acme).reload.deactivated?
  end

  test "users of another account are not found" do
    sign_in_as identities(:amy)

    delete user_path(users(:zoe_globex))
    assert_response :not_found
    assert User.exists?(users(:zoe_globex).id)
  end

  test "without billing, the people page and its menus say nothing of seats or billing" do
    sign_in_as identities(:amy)

    without_billing { get users_path }

    assert_select ".sheet__lede", "See the members and guests in Acme. Guests read only the chats shared with them."
    assert_select "#invite_members_hint", "Separate several addresses with commas."
    assert_select "[data-turbo-confirm=?]", "Make Mike Davis an account owner? They’ll be able to manage settings and permissions."
    assert_select "[data-turbo-confirm*=seat], [data-turbo-confirm*=billing]", count: 0
    assert_select "main", text: /seat|billing|free/i, count: 0
  end

  test "a removed member's agents pause, and run again once an owner gives them a new owner" do
    mike, amy = users(:mike_acme), users(:amy_acme)
    connect_fake_tools(mike)
    agent = mike.agents.create!(name: "Summary", instructions: "Summarize", trigger: :schedule, connection_ids: mike.connections.ids)

    sign_in_as identities(:amy)
    get users_path
    assert_select "form[action=?][data-turbo-confirm*=?]", user_path(mike), "their agents paused"

    delete user_path(mike)
    assert agent.reload.paused?

    get agent_path(agent)
    assert_select ".agent-sheet__state", text: /Paused.*Mike Davis left the account/

    delete agent_pause_path(agent)
    assert_match "new owner", flash[:alert]
    assert agent.reload.paused?

    post agent_handover_path(agent), params: { handover: { user_id: amy.id } }
    assert_equal amy, agent.reload.creator

    delete agent_pause_path(agent)
    assert_not agent.reload.paused?
  end
end
