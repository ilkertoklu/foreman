module Integration::Microsoft::Tool::Calendar
  private
    def parse_time(value)
      Time.zone.parse(value.to_s) if value.present?
    rescue ArgumentError
      nil
    end

    def event_time(event)
      start, finish = Time.zone.parse(event.dig("start", "dateTime").to_s), Time.zone.parse(event.dig("end", "dateTime").to_s)
      start.to_date == finish.to_date ? "#{day(start)} #{start.strftime("%H:%M")}–#{finish.strftime("%H:%M")}" : "#{time(start)} – #{time(finish)}"
    end
end
