require "test_helper"

class Account::JoinCodesControllerTest < ActionDispatch::IntegrationTest
  setup { within_account accounts(:acme) }

  test "owners regenerate the join code" do
    sign_in_as identities(:amy)

    assert_changes -> { accounts(:acme).reload.join_code } do
      patch account_join_code_path
    end
    assert_redirected_to users_path
  end

  test "members can't" do
    sign_in_as identities(:mike)

    patch account_join_code_path
    assert_response :forbidden
  end
end
