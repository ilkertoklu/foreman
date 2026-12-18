require "test_helper"

class Profiles::ShortcutsControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:mike)
    @user = users(:mike_acme)
  end

  test "single keys are on until the person turns them off on their profile, which saves itself" do
    get edit_profile_path
    assert_select "section#preferences[data-controller=autosave] form[action=?] input[type=checkbox][role=switch][name='user[single_key_shortcuts]'][checked]", profile_shortcuts_path
    assert_select "#keyboard_shortcuts_overlay[data-single-keys=true] .shortcuts__note a[href=?]", edit_profile_path(anchor: "preferences")
    assert_select "#keyboard_shortcuts_overlay .shortcuts__row", /\ACommands, at the start of a message\s*\/\z/

    patch profile_shortcuts_path, params: { user: { single_key_shortcuts: "0" } }, as: :turbo_stream

    assert_response :success
    assert_not @user.reload.single_key_shortcuts?
    assert_select "turbo-stream[action=replace][target=keyboard_shortcuts_overlay] template" do
      assert_select "#keyboard_shortcuts_overlay[data-single-keys=false]"
      assert_select ".shortcuts__heading", text: "Git", count: 0
      assert_select ".shortcuts__note", /You’ve turned single-key shortcuts off/
      assert_select ".shortcuts__note a[href=?]", edit_profile_path(anchor: "preferences")
    end
  end

  test "the places and Settings show their keys while single keys are on, the new buttons always" do
    get chats_path
    assert_select ".bar__place[title]", count: 4
    assert_select ".bar__place[title='Chats (G C)']", "Chats"
    assert_select "#user-menu .menu__item", /Settings\s+G ,/
    assert_select ".sheet__actions a[aria-keyshortcuts='Alt+N'][title='New chat (Alt N)']", "New chat"

    get agents_path
    assert_select ".sheet__actions a[aria-keyshortcuts='Alt+A'][title='New agent (Alt A)']", "New agent"

    @user.update!(single_key_shortcuts: false)
    get chats_path
    assert_select ".bar__place[title]", count: 0
    assert_select "#user-menu .menu__item", text: /Settings\s+G ,/, count: 0
    assert_select ".sheet__actions a[aria-keyshortcuts='Alt+N']", "New chat"
  end

  test "without scripts the switch saves and comes back to the profile" do
    patch profile_shortcuts_path, params: { user: { single_key_shortcuts: "0" } }

    assert_redirected_to edit_profile_path(anchor: "preferences")
    assert_not @user.reload.single_key_shortcuts?
  end
end
