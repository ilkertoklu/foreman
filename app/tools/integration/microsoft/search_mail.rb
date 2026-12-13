class Integration::Microsoft::SearchMail < Integration::Microsoft::Tool
  MESSAGE_FIELDS = %w[ id subject from receivedDateTime bodyPreview webLink ].join(",")
  MESSAGES_PER_PAGE = 25
  PAGE_PARAMS = %w[ $skip $skiptoken ].freeze

  def self.title = "Search email"

  description "Searches Outlook email. With an empty query, lists the latest emails in the inbox. " \
    "A page holds at most #{MESSAGES_PER_PAGE} emails; if there are more, the result gives the page value of the next page."
  parameter :query, description: "Words to search for, e.g. a sender's name, a subject or a phrase from the text", required: false
  parameter :since, description: "Emails received on or after this day, e.g. 2026-11-01", required: false
  parameter :until, description: "Emails received on or before this day, e.g. 2026-11-30", required: false
  parameter :page, description: "The next page value from the previous result, with the same query, since and until", required: false

  def read_only? = true

  def execute(query: nil, since: nil, page: nil, **through)
    query = query.to_s.delete('"\\').squish
    first, last = mail_day(since), mail_day(through[:until])

    response = if query.present?
      graph.get("me/messages", { "$top" => MESSAGES_PER_PAGE, "$select" => MESSAGE_FIELDS, "$search" => %("#{search_received_between(query, first, last)}") }.merge(page_params(page)))
    else
      graph.inbox(received: first&.in_time_zone...last&.next_day&.in_time_zone, top: MESSAGES_PER_PAGE, fields: MESSAGE_FIELDS, page: page_params(page))
    end
    messages = response.fetch("value")
    days = " (#{mail_days(first, last)})" if first || last

    return "No emails found #{query.present? ? "for #{query}" : "in the inbox"}#{days}." if messages.empty?

    lines = messages.map.with_index(1) do |message, number|
      "#{number}. #{message["subject"].presence || "(no subject)"} — #{person(message["from"])} — #{time(message["receivedDateTime"])} — " \
        "#{message["webLink"]}\n   id: #{message["id"]}\n   #{message["bodyPreview"].to_s.squish.truncate(200)}"
    end
    next_page = mail_page(response["@odata.nextLink"])
    more = %(\nThere are more emails; for the next page, repeat the same search with page: "#{next_page}".) if next_page
    "#{query.present? ? %(#{quantity(messages.size, "email")} for "#{query}") : "The latest #{quantity(messages.size, "email")} in the inbox"}#{days}:\n#{lines.join("\n")}#{more}"
  end

  private
    def search_received_between(query, first, last)
      days = [ ("received>=#{first.iso8601}" if first), ("received<=#{last.iso8601}" if last) ].compact
      days.any? ? [ "(#{query})", *days ].join(" AND ") : query
    end

    def mail_day(value)
      Date.iso8601(value) if value.present?
    rescue Date::Error
      refuse "Dates must look like 2026-11-01"
    end

    def mail_days(first, last)
      if first && last then "#{day(first)} – #{day(last)}"
      elsif first then "#{day(first)} and later"
      elsif last then "#{day(last)} and earlier"
      end
    end

    def mail_page(next_link)
      URI.encode_www_form(URI.decode_www_form(URI(next_link).query.to_s).to_h.slice(*PAGE_PARAMS)).presence if next_link
    end

    def page_params(page)
      URI.decode_www_form(page.to_s).to_h.slice(*PAGE_PARAMS)
    rescue ArgumentError
      refuse "The page value wasn't recognized; write it exactly as the previous result gave it"
    end
end
