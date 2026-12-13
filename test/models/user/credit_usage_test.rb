require "test_helper"

class User::CreditUsageTest < ActiveSupport::TestCase
  setup do
    @account = accounts(:acme)
    @mike = users(:mike_acme)
    @account.credit_grants.update_all(amount: 1000, remaining: 1000)
  end

  test "the account's credits are measured against what is left and what was spent this month" do
    spend 760, remaining: 240

    limit = @mike.credit_usage.most_pressing
    assert limit.account?
    assert_equal 76, limit.percent_used
    assert @mike.credit_usage.nearing?
    assert_not @mike.credit_usage.running_low?
  end

  test "below three quarters the limit is not near" do
    spend 100, remaining: 900

    assert_equal 10, @mike.credit_usage.percent_used
    assert_not @mike.credit_usage.nearing?
  end

  test "a budget renews at the start of next month and credits without a plan don't renew" do
    travel_to Time.zone.local(2026, 11, 30, 23, 59)
    @mike.account.update!(member_credit_budget: 100)

    account, budget = @mike.credit_usage.limits
    assert_nil account.renews_on
    assert_equal Date.new(2026, 12, 1), budget.renews_on
  end

  test "the account's credits renew with its plan, unless the plan is cancelled" do
    freeze_time
    @account.create_subscription!(plan_key: "standard", seats: 1, current_period_end: 10.days.from_now)
    assert_equal 10.days.from_now.to_date, User.find(@mike.id).credit_usage.most_pressing.renews_on

    @account.subscription.cancel
    assert_nil User.find(@mike.id).credit_usage.most_pressing.renews_on
  end

  test "a few credits left runs low whatever the share" do
    @account.credit_grants.update_all(remaining: Plan::LOW_BALANCE - 1)

    assert @mike.credit_usage.running_low?
    assert_not @mike.credit_usage.used_up?
  end

  test "an account without credits has used them all" do
    @account.credit_grants.update_all(remaining: 0)

    assert @mike.credit_usage.used_up?
    assert_equal 100, @mike.credit_usage.percent_used
  end

  test "a budget that is fuller than the account's credits is the one shown" do
    @mike.account.update!(member_credit_budget: 100)
    spend 91, remaining: 909

    limit = @mike.credit_usage.most_pressing
    assert limit.budget?
    assert_equal 91, limit.percent_used
    assert limit.running_low?
  end

  test "the account's credits running out wins over a budget with room left" do
    @mike.account.update!(member_credit_budget: 1000)
    spend 10, remaining: 0

    assert @mike.credit_usage.most_pressing.account?
    assert @mike.credit_usage.used_up?
  end

  private
    def spend(credits, remaining:)
      @account.credit_charges.create!(user: @mike, amount: credits)
      @account.credit_grants.update_all(remaining: remaining)
    end
end
