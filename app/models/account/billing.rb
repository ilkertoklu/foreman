module Account::Billing
  extend ActiveSupport::Concern

  included do
    has_one :subscription, dependent: :destroy
    has_many :purchases, dependent: :destroy
  end

  def plan
    active_subscription&.plan
  end

  def active_subscription
    subscription if subscription&.active?
  end

  def seats
    members.count
  end

  def subscribe(plan_key, seats:, purchase:)
    transaction do
      record = subscription || build_subscription
      period_start = [ record.current_period_end, Time.current ].compact.max
      record.update!(plan_key: plan_key, seats: seats, current_period_end: period_start + 1.month, canceled_at: nil)
      grant_credits Plan.find(plan_key).credits(seats), source: :plan, expires_at: record.current_period_end, purchase: purchase
    end
  end
end
