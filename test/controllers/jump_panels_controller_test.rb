require "test_helper"

class JumpPanelsControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
    @amy = users(:amy_acme)
    @chat = @amy.chats.start("Refund policy", model: ChatModel.default_for(@amy), project: projects(:budget))
  end

  test "a row's Edit and a project's Show or Hide name the keys that work them" do
    get jump_panel_path

    assert_select ".jump-panel__action[popovertarget=?][aria-keyshortcuts='.'][title='Edit (.)']", dom_id(@chat, :jump_panel_menu)
    assert_select ".jump-panel__toggle[aria-keyshortcuts='ArrowRight ArrowLeft']" do
      assert_select ".jump-panel__when-open[title='Hide (←)']"
      assert_select ".jump-panel__when-closed[title='Show (→)']"
    end
  end

  test "with single keys turned off, Edit names no key" do
    @amy.update!(single_key_shortcuts: false)

    get jump_panel_path

    assert_select ".jump-panel__action[popovertarget=?]", dom_id(@chat, :jump_panel_menu) do |edit|
      assert_nil edit.first["aria-keyshortcuts"]
      assert_nil edit.first["title"]
    end
  end
end
