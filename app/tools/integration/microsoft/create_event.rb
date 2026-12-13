class Integration::Microsoft::CreateEvent < Integration::Microsoft::Tool
  include Calendar

  def self.title = "Create event"

  description "Adds an event to the Outlook calendar. Attendees get the invitation right away."
  parameter :subject
  parameter :start, description: "Start time in UTC, e.g. 2026-10-27T14:00"
  parameter :end, description: "End time in UTC"
  parameter :attendees, description: "Attendee email addresses, separated by commas", required: false
  parameter :location, required: false
  parameter :body, description: "Description", required: false
  parameter :online, type: "boolean", description: "Whether to add a Teams meeting", required: false

  def execute(subject:, start:, attendees: nil, location: nil, body: nil, online: nil, **through)
    start, finish = parse_time(start), parse_time(through[:end])
    refuse "Start and end must look like 2026-10-27T14:00" unless start && finish
    refuse "The end must come after the start" unless finish > start

    event = graph.post("me/events", {
      subject: subject, start: graph_time(start), end: graph_time(finish),
      location: ({ displayName: location } if location.present?),
      body: ({ contentType: "Text", content: body } if body.present?),
      attendees: recipients(attendees).map { it.merge(type: "required") },
      isOnlineMeeting: online == true, onlineMeetingProvider: ("teamsForBusiness" if online == true)
    }.compact)
    "Event created: #{event["subject"]}, #{event_time(event)} — #{event["webLink"]}"
  end

  private
    def graph_time(time)
      { dateTime: time.strftime("%Y-%m-%dT%H:%M:%S"), timeZone: Time.zone.name }
    end
end
