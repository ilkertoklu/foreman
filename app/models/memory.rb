class Memory < ApplicationRecord
  MAX_LENGTH = 200
  LIMIT_PER_USER = 100

  belongs_to :user
  belongs_to :chat, optional: true

  normalizes :content, with: -> { it.squish }

  validates :content, presence: true, length: { maximum: MAX_LENGTH }
  validate :room_left, on: :create

  scope :chronologically, -> { order(:created_at, :id) }
  scope :recent, -> { order(created_at: :desc, id: :desc) }

  private
    def room_left
      errors.add :base, "Memory is full (#{LIMIT_PER_USER} notes). To remember something new, forget older ones in the Memory section of Settings › Assistant." if user && user.memories.count >= LIMIT_PER_USER
    end
end
