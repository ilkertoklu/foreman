require "test_helper"

class SubscriptionTest < ActiveSupport::TestCase
  setup do
    @account = accounts(:acme)
    Current.user = users(:amy_acme)
  end

  teardown { Current.reset }

  test "due subscriptions renew through the gateway; canceled ones lapse" do
    @account.purchases.for_plan("standard", seats: 2).tap(&:save!).complete(reference: "ref")

    travel 1.month + 1.day do
      assert_difference -> { @account.credit_grants.plan.count }, 1 do
        Subscription.renew_due
      end
      assert @account.subscription.reload.active?

      @account.subscription.cancel
    end

    travel 2.months + 2.days do
      assert_no_difference -> { @account.credit_grants.count } do
        Subscription.renew_due
      end
      assert_nil @account.reload.plan
    end
  end

  test "a subscription cancelled after the renewal batch was loaded isn't charged" do
    @account.purchases.for_plan("standard", seats: 2).tap(&:save!).complete(reference: "ref")

    travel 1.month + 1.day do
      loaded = Subscription.due_for_renewal.find(@account.subscription.id)
      @account.subscription.cancel

      assert_no_difference -> { @account.purchases.count } do
        loaded.renew
      end
      assert @account.subscription.reload.canceled?
    end
  end

  test "a renewal started again while the first is still charging charges once" do
    @account.purchases.for_plan("standard", seats: 2).tap(&:save!).complete(reference: "ref")
    period_end = @account.subscription.current_period_end

    travel 1.month do
      overlapping = Subscription.find(@account.subscription.id)
      charges = 0
      gateway = PaymentGateway::Simulated.dup
      gateway.define_singleton_method(:charge_renewal) do |purchase|
        charges += 1
        overlapping.renew if charges == 1
        "ref_#{charges}"
      end

      with_payment_gateway(gateway) { @account.subscription.renew }

      assert_equal 1, charges
      assert_equal period_end + 1.month, @account.subscription.reload.current_period_end
    end
  end

  test "a renewal bills today's team size" do
    @account.purchases.for_plan("standard", seats: 2).tap(&:save!).complete(reference: "ref")
    @account.join(identities(:zoe), name: "Zoe")

    travel(1.month + 1.day) { Subscription.renew_due }

    assert_equal [ 14_000, 4 ], @account.purchases.paid.recent.first.values_at(:amount_cents, :seats)
    assert_equal 4_000, @account.credit_grants.plan.order(:id).last.amount
  end

  test "a plan renews before its period ends, so its credits never lapse" do
    @account.purchases.for_plan("standard", seats: 2).tap(&:save!).complete(reference: "ref")
    period_end = @account.subscription.current_period_end

    travel_to(period_end - 2.hours) { Subscription.renew_due }

    travel_to period_end + 1.minute do
      assert_equal "standard", @account.reload.plan.key
      assert_equal 3_000, @account.credit_grants.plan.active.sum(:remaining)
    end
    assert_equal period_end + 1.month, @account.subscription.reload.current_period_end
  end

  test "one subscription's error doesn't stop the others renewing" do
    accounts(:globex).create_subscription!(plan_key: "standard", seats: 1, current_period_end: 1.hour.from_now)
    users(:zoe_globex).member!
    @account.purchases.for_plan("standard", seats: 2).tap(&:save!).complete(reference: "ref")
    Current.reset

    travel 1.month do
      assert_difference -> { @account.credit_grants.plan.count }, 1 do
        Subscription.renew_due
      end
    end
  end

  test "a failed renewal lets the plan lapse instead of retrying every day" do
    @account.purchases.for_plan("standard", seats: 2).tap(&:save!).complete(reference: "ref")

    travel 1.month + 1.day do
      without_payment_gateway do
        assert_difference -> { @account.purchases.failed.count }, 1 do
          2.times { Subscription.renew_due }
        end
      end
      assert @account.subscription.reload.canceled?
      assert_nil @account.reload.plan
    end
  end

  private
    def without_payment_gateway(&)
      with_payment_gateway(nil, &)
    end

    def with_payment_gateway(gateway)
      original = PaymentGateway.method(:current)
      PaymentGateway.define_singleton_method(:current) { gateway }
      yield
    ensure
      PaymentGateway.define_singleton_method(:current, original)
    end
end
