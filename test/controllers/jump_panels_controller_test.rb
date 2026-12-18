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

  test "a page counts the decisions waiting once and names the side panel's projects and agents from the rows it loads" do
    [ "all", "agents", "chats" ].each do |view|
      cookies[:sidebar_view] = view
      queries = queries_during { get agents_path }

      assert_equal 1, queries.count { it.include?("decision_snoozes") }, "in the #{view} view"
      assert_equal (view == "chats" ? 1 : 0), queries.count { it.match?(/SELECT "agents"."id", "agents"."name"/) }, "in the #{view} view"
      assert_empty queries.grep(/SELECT "projects"."id", "projects"."name"/), "in the #{view} view"
      assert_select "[data-controller=stream-catch-up][data-stream-catch-up-shown-value=?]", @amy.navigation_names_version
    end
  end

  private
    def queries_during(&)
      queries = []
      collect = ->(*, payload) { queries << payload[:sql] unless payload[:name].in?([ "SCHEMA", "TRANSACTION" ]) }
      ActiveSupport::Notifications.subscribed(collect, "sql.active_record", &)
      queries
    end
end
