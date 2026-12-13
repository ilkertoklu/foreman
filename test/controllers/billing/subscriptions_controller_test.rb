require "test_helper"

class Billing::SubscriptionsControllerTest < ActionDispatch::IntegrationTest
  setup { within_account accounts(:acme) }

  test "canceling without a plan is not found" do
    sign_in_as identities(:amy)

    delete billing_subscription_path

    assert_response :not_found
  end
end
