class Purchase < ApplicationRecord
  belongs_to :account
  belongs_to :user, default: -> { Current.user }
  has_many :credit_grants, dependent: :delete_all

  enum :kind, %w[ plan top_up ].index_by(&:itself)
  STATUSES = { "pending" => "Pending", "paid" => "Paid", "failed" => "Failed" }.freeze

  enum :status, STATUSES.keys.index_by(&:itself), default: :pending

  scope :recent, -> { order(created_at: :desc) }

  def self.for_plan(plan_key, seats:)
    new(kind: :plan, plan_key: plan_key, seats: seats, amount_cents: Plan.find(plan_key).price_cents(seats))
  end

  def self.for_top_up
    new(kind: :top_up, amount_cents: Plan::TOP_UP_PRICE_CENTS)
  end

  def status_name
    STATUSES.fetch(status)
  end

  def description
    top_up? ? "#{Plan::TOP_UP_CREDITS}-credit top-up" : "#{Plan.find(plan_key).name} plan · #{seats} #{"person".pluralize(seats)} · 1 month"
  end

  def complete(reference:)
    with_lock do
      if pending?
        update!(status: :paid, paid_at: Time.current, gateway_reference: reference)
        fulfill
        true
      else
        false
      end
    end
  end

  private
    def fulfill
      if top_up?
        account.grant_credits Plan::TOP_UP_CREDITS, source: :top_up, expires_at: Plan::TOP_UP_VALIDITY.from_now, purchase: self
      else
        account.subscribe plan_key, seats: seats, purchase: self
      end
    end
end
