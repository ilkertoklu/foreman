class Session < ApplicationRecord
  IDLE_LIMIT = 3.months
  LAST_ACTIVE_RESOLUTION = 1.day

  BROWSERS = { "Edg" => "Edge", "OPR" => "Opera", "Firefox" => "Firefox", "Chrome" => "Chrome", "Safari" => "Safari" }.freeze
  DEVICES = { "iPhone" => "iPhone", "iPad" => "iPad", "Android" => "Android", "Windows" => "Windows", "Mac OS X" => "Mac", "Linux" => "Linux" }.freeze

  belongs_to :identity

  after_destroy_commit -> { identity.reconnect_streams }

  scope :active, -> { where(updated_at: IDLE_LIMIT.ago..) }
  scope :recent, -> { order(updated_at: :desc) }
  scope :starting_with, ->(session) { in_order_of(:id, [ session.id ], filter: false).recent }

  def self.cleanup
    where(updated_at: ...IDLE_LIMIT.ago).delete_all
  end

  def resume
    touch if updated_at.before?(LAST_ACTIVE_RESOLUTION.ago)
    self
  end

  def device_name
    agent = user_agent.to_s
    browser = BROWSERS.find { |mark, _| agent.include?(mark) }&.last
    device = DEVICES.find { |mark, _| agent.include?(mark) }&.last
    [ browser, device ].compact.join(" · ").presence || "Unknown browser"
  end
end
