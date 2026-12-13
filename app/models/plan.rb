class Plan
  PLANS = {
    "standard" => { name: "Standard", credits_per_seat: 1_000, price_cents_per_seat: 3_500 },
    "professional" => { name: "Professional", credits_per_seat: 5_000, price_cents_per_seat: 16_500 },
    "enterprise" => { name: "Enterprise", credits_per_seat: 10_000, price_cents_per_seat: 31_000 }
  }.freeze

  CREDITS_PER_DOLLAR = 100
  TRIAL_CREDITS = 250
  TRIAL_LENGTH = 30.days
  TOP_UP_CREDITS = 500
  TOP_UP_PRICE_CENTS = 1_900
  TOP_UP_VALIDITY = 12.months
  FREE_REQUESTS_PER_DAY = 30
  LOW_BALANCE = 50

  attr_reader :key, :name, :credits_per_seat, :price_cents_per_seat

  def self.all
    PLANS.map { |key, attributes| new(key:, **attributes) }
  end

  def self.find(key)
    new(key: key, **PLANS.fetch(key.to_s) { raise ActiveRecord::RecordNotFound })
  end

  def initialize(key:, name:, credits_per_seat:, price_cents_per_seat:)
    @key, @name, @credits_per_seat, @price_cents_per_seat = key, name, credits_per_seat, price_cents_per_seat
  end

  def price_cents(seats)
    price_cents_per_seat * seats
  end

  def credits(seats)
    credits_per_seat * seats
  end
end
