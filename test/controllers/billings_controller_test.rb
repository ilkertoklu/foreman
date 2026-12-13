require "test_helper"

class BillingsControllerTest < ActionDispatch::IntegrationTest
  setup { within_account accounts(:acme) }

  test "owners see the balance and plans" do
    sign_in_as identities(:amy)

    get billing_path

    assert_response :success
    assert_select "#credit_balance", "10,000"
    assert_select "#plan_professional", "Professional"
    assert_select "button[aria-describedby=plan_professional]"
  end

  test "each plan says about how many answers its credits buy on the default model" do
    sign_in_as identities(:amy)

    get billing_path

    assert_select "#plan_row_standard .plan__fact", "1,000 credits per person each month"
    assert_select "#plan_row_standard .plan__fact", /\AAbout [\d,]+ answers per person each month with the default model\z/
  end

  test "the page holds this month's usage: the owner's own, everyone's by person, and the budget everyone gets" do
    accounts(:acme).credit_charges.create!(user: users(:mike_acme), amount: 12.5)
    accounts(:acme).credit_charges.create!(user: users(:amy_acme), amount: 2)
    accounts(:acme).update!(member_credit_budget: 100)
    sign_in_as identities(:amy)

    get billing_path

    assert_select "#your_usage #spending", "2"
    assert_select "#your_usage .settings__fact-value", "100 credits"
    assert_equal [ "Mike Davis", "Amy Young" ], css_select("#usage_by_person .settings__row-title").map(&:text)
    assert_select "##{dom_id(users(:mike_acme), :spending)}", "12.5 / 100"
    assert_select "#usage_by_person[data-controller=autosave] input[name='account[member_credit_budget]'][data-autosave-on-leave]"
  end

  test "payments are listed, and without one the page says so" do
    sign_in_as identities(:amy)

    get billing_path
    assert_select "#purchases .settings__empty", "No payments yet."

    post billing_top_up_path
    post billing_purchase_simulation_path(Purchase.last)

    get billing_path
    assert_select "#purchases .settings__row", 1
  end

  test "members can't see billing" do
    sign_in_as identities(:mike)

    get billing_path
    assert_response :forbidden

    post billing_top_up_path
    assert_response :forbidden
  end

  test "buying credits goes through checkout and adds them" do
    sign_in_as identities(:amy)

    post billing_top_up_path
    purchase = Purchase.last
    assert_redirected_to billing_purchase_simulation_path(purchase)

    assert_difference -> { accounts(:acme).credit_balance }, Plan::TOP_UP_CREDITS do
      post billing_purchase_simulation_path(purchase)
    end
    assert_redirected_to billing_path
    assert purchase.reload.paid?
  end

  test "choosing a plan and canceling it" do
    sign_in_as identities(:amy)

    post billing_plan_purchases_path, params: { plan: "professional" }
    post billing_purchase_simulation_path(Purchase.last)
    assert_equal "professional", accounts(:acme).reload.plan.key
    assert_equal 3, accounts(:acme).subscription.seats

    get billing_path
    assert_select "#plan_professional .plan__current", "Current"
    assert_select "#subscription_status", /renews on/
    assert_select "#trial", count: 0

    delete billing_subscription_path
    assert accounts(:acme).subscription.reload.canceled?

    get billing_path
    assert_select "#subscription_status", /ends on/
  end

  test "without billing, the billing pages aren't there" do
    sign_in_as identities(:amy)

    without_billing do
      get billing_path
      assert_response :not_found

      post billing_top_up_path
      assert_response :not_found

      post billing_plan_purchases_path, params: { plan: "standard" }
      assert_response :not_found

      delete billing_subscription_path
      assert_response :not_found
    end

    assert_empty accounts(:acme).purchases
  end
end
