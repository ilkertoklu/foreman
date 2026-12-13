class CreditGrant < ApplicationRecord
  belongs_to :account
  belongs_to :purchase, optional: true

  enum :source, %w[ trial plan top_up adjustment ].index_by(&:itself)

  scope :active, -> { where(expires_at: nil).or(where(expires_at: Time.current..)) }
  scope :spendable, -> { active.where(remaining: 0.000001..) }
  scope :expiring_first, -> { order(Arel.sql("expires_at IS NULL, expires_at, id")) }

  before_validation -> { self.remaining ||= amount }, on: :create
end
