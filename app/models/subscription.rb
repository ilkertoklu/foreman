class Subscription < ApplicationRecord
  RENEWAL_LEAD_TIME = 1.day

  belongs_to :account

  scope :due_for_renewal, -> {
    where(canceled_at: nil, current_period_end: ..RENEWAL_LEAD_TIME.from_now)
      .where(arel_table[:renewal_attempted_for].is_distinct_from(arel_table[:current_period_end]))
  }

  def self.renew_due
    due_for_renewal.find_each { |subscription| Rails.error.handle { subscription.renew } }
  end

  def plan
    Plan.find(plan_key)
  end

  def active?
    current_period_end.future?
  end

  def canceled?
    canceled_at.present?
  end

  def cancel
    update!(canceled_at: Time.current)
  end

  def renew
    return unless claim_renewal

    gateway = PaymentGateway.current
    purchase = account.purchases.for_plan(plan_key, seats: account.seats)
    purchase.update!(user: account.owners.first, gateway: gateway&.name)

    if gateway && (reference = gateway.charge_renewal(purchase))
      purchase.complete(reference: reference)
    else
      purchase.failed!
      cancel
    end
  end

  private
    # Claimed before the charge, not locked across it: a lock would hold SQLite's write lock for the whole HTTP call.
    def claim_renewal
      self.class.due_for_renewal.where(id: id, current_period_end: current_period_end).update_all(renewal_attempted_for: current_period_end) == 1
    end
end
