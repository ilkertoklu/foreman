require "test_helper"

class Users::MembershipsControllerTest < ActionDispatch::IntegrationTest
  setup { within_account accounts(:acme) }

  test "members can't make a guest a member" do
    sign_in_as identities(:mike)

    post user_membership_path(users(:customer_acme))

    assert_response :forbidden
    assert users(:customer_acme).reload.guest?
  end
end
