require "test_helper"

class PurchaseTest < ActiveSupport::TestCase
  setup do
    @account = accounts(:acme)
    Current.user = users(:amy_acme)
  end

  teardown { Current.reset }

  test "a paid top-up adds credits valid for a year, once" do
    freeze_time
    purchase = @account.purchases.for_top_up.tap(&:save!)

    assert_difference -> { @account.credit_balance }, Plan::TOP_UP_CREDITS do
      assert purchase.complete(reference: "ref1")
      assert_not purchase.complete(reference: "ref2")
    end
    assert_equal 12.months.from_now, @account.credit_grants.top_up.sole.expires_at
    assert_equal 1_900, purchase.amount_cents
  end

  test "a paid plan subscribes the account and adds a month of credits per person" do
    purchase = @account.purchases.for_plan("standard", seats: 2).tap(&:save!)
    assert_equal 7_000, purchase.amount_cents

    purchase.complete(reference: "ref")

    assert_equal "standard", @account.reload.plan.key
    assert_equal 2_000, @account.credit_grants.plan.order(:id).last.amount
  end
end
