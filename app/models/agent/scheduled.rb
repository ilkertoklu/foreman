module Agent::Scheduled
  extend ActiveSupport::Concern

  FREQUENCIES = { "minutes" => "Every few minutes", "hourly" => "Every hour", "daily" => "Every day",
                  "weekdays" => "Every weekday", "weekly" => "Every week", "monthly" => "Every month" }.freeze
  INTERVALS = [ 15, 20, 30 ].freeze
  DAYS_OF_MONTH = 1..28
  EVERY_DAY_OF_WEEK = Date::DAYNAMES.map { "Every #{it}" }.freeze
  MAX_TIMES = 6
  TIME = /\A([01]\d|2[0-3]):[0-5]\d\z/

  included do
    normalizes :time_of_day, with: ->(text) do
      text.split(/[\s,;]+/).compact_blank.map { it.match(/\A(\d{1,2})[:.](\d{2})\z/) ? format("%02d:%s", $1.to_i, $2) : it }.uniq.sort.join(", ")
    end

    enum :frequency, FREQUENCIES.keys.index_by(&:itself), validate: true

    with_options on: %i[ create update ] do
      validates :day_of_week, inclusion: { in: 0..6 }, if: :triggered_by_schedule?
      validates :day_of_month, inclusion: { in: DAYS_OF_MONTH }, if: -> { triggered_by_schedule? && monthly? }
      validates :interval_minutes, inclusion: { in: INTERVALS }, if: -> { triggered_by_schedule? && minutes? }
      validate :times_are_valid, if: :runs_at_set_times?
    end

    before_save :compile_schedule

    scope :due, -> { active.triggered_by_schedule.where(next_run_at: ..Time.current) }
  end

  class_methods do
    def run_due
      due.find_each do |agent|
        agent.run_on_schedule if agent.claim_scheduled_run && !agent.running?
      end
    end
  end

  def claim_scheduled_run
    self.class.where(id: id, next_run_at: next_run_at).update_all(next_run_at: next_time_after(Time.current)) == 1
  end

  def run_on_schedule
    if account.can_spend?(chat_model)
      Rails.error.handle { run_later(trigger: :schedule) }
    elsif !chat_model&.free?
      account.notify_credits_exhausted
    end
  end

  def next_scheduled_run_at
    next_run_at if triggered_by_schedule?
  end

  def schedule_summary
    timetable.summary
  end

  def runs_at_set_times?
    triggered_by_schedule? && (daily? || weekdays? || weekly? || monthly?)
  end

  def times
    timetable.times
  end

  private
    def timetable
      Agent::Timetable.new(frequency:, interval_minutes:, day_of_week:, day_of_month:, time_of_day:)
    end

    def times_are_valid
      if times.empty? || times.any? { !it.match?(TIME) }
        errors.add :time_of_day, "must be in HH:MM format, for example 09:00 or 09:00, 14:30"
      elsif times.size > MAX_TIMES
        errors.add :time_of_day, "can have at most #{MAX_TIMES} times"
      end
    end

    def compile_schedule
      if triggered_by_schedule?
        self.schedule = crons.join("; ")
        self.next_run_at = next_time_after(Time.current) if schedule_changed? || next_run_at.nil?
      elsif watching?
        self.schedule = nil
        self.next_run_at ||= Time.current
      else
        self.schedule = self.next_run_at = nil
      end
    end

    def crons
      days = { "daily" => "* * *", "weekdays" => "* * 1-5", "weekly" => "* * #{day_of_week}", "monthly" => "#{day_of_month} * *" }

      if minutes? then [ "*/#{interval_minutes} * * * *" ]
      elsif hourly? then [ "0 * * * *" ]
      else
        times.map { it.split(":").map(&:to_i) }.group_by(&:last).map do |minute, pairs|
          "#{minute} #{pairs.map(&:first).join(",")} #{days[frequency]}"
        end
      end
    end

    def next_time_after(time)
      schedule.split("; ").map { Fugit::Cron.parse("#{it} #{Time.zone.tzinfo.name}").next_time(time).to_t }.min
    end
end
