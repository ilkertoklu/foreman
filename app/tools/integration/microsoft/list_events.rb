class Integration::Microsoft::ListEvents < Integration::Microsoft::Tool
  include Calendar

  EVENTS_PER_LIST = 50
  ATTENDEES_PER_EVENT = 8

  def self.title = "Show calendar"

  description "Lists the events on the Outlook calendar. Times are in UTC."
  parameter :start, description: "Start, e.g. 2026-10-27 or 2026-10-27T09:00; today if empty", required: false
  parameter :end, description: "End; a date alone includes that whole day; 7 days after the start if empty", required: false

  def read_only? = true

  def execute(start: nil, **through)
    finish = through_whole_day_unless_timed(through[:end])
    from = parse_time(start) || Time.current.beginning_of_day
    to = finish || from + 7.days
    response = graph.get("me/calendarView", "startDateTime" => from.iso8601, "endDateTime" => to.iso8601, "$top" => EVENTS_PER_LIST,
      "$orderby" => "start/dateTime", "$select" => "id,subject,start,end,location,organizer,attendees,isOnlineMeeting,webLink,isCancelled")
    events = response.fetch("value")

    return "No events from #{day(from)} to #{day(to)}." if events.empty?

    lines = events.map do |event|
      details = [ event.dig("location", "displayName").presence, ("Teams" if event["isOnlineMeeting"]), ("canceled" if event["isCancelled"]),
        ("organizer: #{person(event["organizer"])}" if event["organizer"]), (attendees(event["attendees"]) if event["attendees"].present?) ].compact
      "- #{event_time(event)} #{event["subject"].presence || "(untitled)"}#{" (#{details.join(", ")})" if details.any?} — #{event["webLink"]}\n  id: #{event["id"]}"
    end
    more = "\nThere are more events in this range; narrow the range to see them." if response["@odata.nextLink"].present?
    "#{quantity(events.size, "event")} from #{day(from)} to #{day(to)} (UTC):\n#{lines.join("\n")}#{more}"
  end

  private
    def attendees(list)
      more = " and #{list.size - ATTENDEES_PER_EVENT} more" if list.size > ATTENDEES_PER_EVENT
      "attendees: #{people(list.first(ATTENDEES_PER_EVENT))}#{more}"
    end

    def through_whole_day_unless_timed(value)
      parse_time(value)&.then { value.to_s.include?("T") ? it : it.end_of_day }
    end
end
