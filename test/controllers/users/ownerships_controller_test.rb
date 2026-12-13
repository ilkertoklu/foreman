require "test_helper"

class Users::OwnershipsControllerTest < ActionDispatch::IntegrationTest
  setup { within_account accounts(:acme) }

  test "an owner hands ownership to a member, who can then step back" do
    sign_in_as identities(:amy)

    post user_ownership_path(users(:mike_acme))
    assert_redirected_to users_path
    assert users(:mike_acme).reload.owner?

    delete user_ownership_path(users(:amy_acme))
    assert users(:amy_acme).reload.member?
  end

  test "the members page offers the actions an owner may take" do
    sign_in_as identities(:amy)

    get users_path

    assert_select "form[action=?]", user_ownership_path(users(:mike_acme))
    assert_select "form[action=?]", user_ownership_path(users(:amy_acme)), count: 0
  end

  test "the last owner can't step back" do
    sign_in_as identities(:amy)

    delete user_ownership_path(users(:amy_acme))

    assert_redirected_to users_path
    assert users(:amy_acme).reload.owner?
  end

  test "members can't make owners" do
    sign_in_as identities(:mike)

    post user_ownership_path(users(:mike_acme))

    assert_response :forbidden
    assert users(:mike_acme).reload.member?
  end
end
