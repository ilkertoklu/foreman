class User::CreditUsage
  NEARING_FROM_PERCENT = 75
  RUNNING_LOW_FROM_PERCENT = 90

  Limit = Data.define(:kind, :spent, :total, :renews_on) do
    def account?
      kind == :account
    end

    def budget?
      kind == :budget
    end

    def percent_used
      total.positive? ? [ (spent * 100 / total).floor, 100 ].min : 100
    end

    def remaining
      [ total - spent, 0 ].max
    end

    def used_up?
      spent >= total
    end

    def running_low?
      percent_used >= RUNNING_LOW_FROM_PERCENT || (account? && remaining < Plan::LOW_BALANCE)
    end

    def nearing?
      percent_used >= NEARING_FROM_PERCENT || running_low?
    end

    def urgency
      [ used_up? ? 1 : 0, running_low? ? 1 : 0, percent_used ]
    end
  end

  def initialize(user)
    @user = user
  end

  def limits
    @limits ||= [ account_limit, budget_limit ].compact
  end

  def most_pressing
    @most_pressing ||= limits.max_by(&:urgency)
  end

  delegate :nearing?, :running_low?, :used_up?, :percent_used, to: :most_pressing

  private
    attr_reader :user

    def account
      user.account
    end

    def account_limit
      spent = account.credits_spent
      Limit.new(kind: :account, spent: spent, total: spent + account.credit_balance, renews_on: plan_renews_on)
    end

    def budget_limit
      if budget = user.monthly_credit_budget
        Limit.new(kind: :budget, spent: user.credits_spent, total: budget, renews_on: Date.current.next_month.beginning_of_month)
      end
    end

    def plan_renews_on
      account.subscription.current_period_end.to_date if account.plan && !account.subscription.canceled?
    end
end
