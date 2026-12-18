require "test_helper"

class UsersHelperTest < ActionView::TestCase
  setup do
    @guest = users(:customer_acme)
    Current.user = users(:amy_acme)
  end

  test "a guest's row names only the projects the reader can see" do
    mike = users(:mike_acme)
    assert_equal "Projects: #{projects(:budget).name}", guest_note(@guest, visible_projects: mike.visible_projects)

    projects(:budget).update!(all_access: false, creator: users(:amy_acme))
    assert_nil guest_note(@guest, visible_projects: mike.visible_projects)
  end

  test "a guest without projects says so" do
    @guest.invited_projects.clear
    assert_match "Projects: none", guest_note(@guest, visible_projects: users(:amy_acme).visible_projects)
  end

  test "an account opens on its own project, or on its chats for a guest" do
    slug = accounts(:acme).slug

    assert_equal project_path(projects(:acme_hq), script_name: slug), account_page_path(users(:amy_acme))
    assert_equal project_path(projects(:acme_hq), script_name: slug), account_page_path(users(:mike_acme))
    assert_equal root_path(script_name: slug), account_page_path(users(:customer_acme))
  end
end
