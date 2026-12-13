Agent::Timetable = Data.define(:frequency, :interval_minutes, :day_of_week, :day_of_month, :time_of_day) do
  def initialize(frequency:, interval_minutes: nil, day_of_week: nil, day_of_month: nil, time_of_day: nil) = super

  def summary
    case frequency
    when "minutes" then "Every #{interval_minutes} minutes"
    when "hourly" then Agent::Scheduled::FREQUENCIES.fetch("hourly")
    when "weekly" then "#{Agent::Scheduled::EVERY_DAY_OF_WEEK[day_of_week]} at #{times.to_sentence}"
    when "monthly" then "On day #{day_of_month} of every month at #{times.to_sentence}"
    else "#{Agent::Scheduled::FREQUENCIES[frequency]} at #{times.to_sentence}"
    end
  end

  def times
    time_of_day.to_s.split(", ")
  end
end
