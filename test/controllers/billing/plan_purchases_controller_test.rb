require "test_helper"

class Billing::PlanPurchasesControllerTest < ActionDispatch::IntegrationTest
  setup { within_account accounts(:acme) }

  test "an unknown plan is not found" do
    sign_in_as identities(:amy)

    post billing_plan_purchases_path, params: { plan: "unlimited" }

    assert_response :not_found
  end

  test "members can't buy a plan" do
    sign_in_as identities(:mike)

    assert_no_difference -> { Purchase.count } do
      post billing_plan_purchases_path, params: { plan: "standard" }
    end

    assert_response :forbidden
  end
end
