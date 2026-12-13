class Subscription < ApplicationRecord
  RENEWAL_LEAD_TIME = 1.day

  belongs_to :account

  scope :due_for_renewal, -> { where(canceled_at: nil, current_period_end: ..RENEWAL_LEAD_TIME.from_now) }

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
    return unless self.class.due_for_renewal.exists?(id)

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
end
