class MagicLink < ApplicationRecord
  CODE_LENGTH = 6
  EXPIRATION_TIME = 15.minutes
  MAX_FAILED_ATTEMPTS = 5

  belongs_to :identity

  enum :purpose, %w[ sign_in sign_up ].index_by(&:itself), prefix: :for, default: :sign_in

  normalizes :code, with: -> { it.gsub(/\D/, "") }

  scope :active, -> { where(expires_at: Time.current..) }
  scope :stale, -> { where(expires_at: ...Time.current) }

  before_validation :generate_code, :set_expiration, on: :create

  class << self
    def consume(code)
      active.find_by(code: code)&.consume
    end

    def record_failed_attempt
      active.find_each do |link|
        link.increment!(:failed_attempts)
        link.destroy if link.failed_attempts >= MAX_FAILED_ATTEMPTS
      end
    end

    def cleanup
      stale.delete_all
    end
  end

  def consume
    self if self.class.where(id: id).delete_all == 1
  end

  private
    def generate_code
      self.code ||= loop do
        candidate = Array.new(CODE_LENGTH) { SecureRandom.random_number(10) }.join
        break candidate unless self.class.exists?(code: candidate)
      end
    end

    def set_expiration
      self.expires_at ||= EXPIRATION_TIME.from_now
    end
end
