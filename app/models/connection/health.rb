module Connection::Health
  extend ActiveSupport::Concern

  class Unreachable < StandardError; end

  included do
    scope :working, -> { where(broken_at: nil) }
    scope :broken, -> { where.not(broken_at: nil) }
    scope :usable, -> { connected.working }
  end

  def broken?
    broken_at.present?
  end

  def usable?
    connected? && !broken?
  end

  def check_health
    reach
    update!(broken_at: nil, failure: nil) if broken?
    note_who_signed_in if signed_in_as.blank?
    true
  rescue Unreachable => error
    broke error.message
    false
  end

  def broke(failure)
    update!(broken_at: broken_at || Time.current, failure: failure)
  end

  private
    def reach
      integration.check(self)
    rescue *Upstream::FAILURES => error
      raise Unreachable, "Couldn’t reach the #{display_name} server: #{failure_detail(error)}"
    end

    def failure_detail(error)
      if error.try(:timeout?)
        "no answer within #{Integration::CALL_TIMEOUT.in_seconds.to_i} seconds"
      elsif server_errors_may_describe_private_hosts?
        "the server didn’t answer or didn’t accept the token"
      else
        error.message.truncate(120, omission: "…")
      end
    end

    def server_errors_may_describe_private_hosts?
      custom?
    end
end
