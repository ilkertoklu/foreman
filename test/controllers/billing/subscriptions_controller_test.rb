require "test_helper"

class Billing::SubscriptionsControllerTest < ActionDispatch::IntegrationTest
  setup { within_account accounts(:acme) }

  test "canceling without a plan is not found" do
    sign_in_as identities(:amy)

    delete billing_subscription_path

    assert_response :not_found
  end

  test "members can't cancel the plan" do
    subscription = accounts(:acme).create_subscription!(plan_key: "standard", seats: 2, current_period_end: 10.days.from_now)
    sign_in_as identities(:mike)

    delete billing_subscription_path

    assert_response :forbidden
    assert_not subscription.reload.canceled?
  end
end
