require "test_helper"

class Billing::PlanPurchasesControllerTest < ActionDispatch::IntegrationTest
  setup { within_account accounts(:acme) }

  test "an unknown plan is not found" do
    sign_in_as identities(:amy)

    post billing_plan_purchases_path, params: { plan: "unlimited" }

    assert_response :not_found
  end
end
