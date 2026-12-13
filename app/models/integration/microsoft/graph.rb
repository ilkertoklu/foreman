class Integration::Microsoft::Graph
  URL = "https://graph.microsoft.com/v1.0/"
  CHANNEL_POSTS = 20
  MAX_TEAMS = 20

  def initialize(authorization, scope = nil)
    @authorization, @scope = authorization, scope
  end

  def with_scope(scope)
    self.class.new(@authorization, scope)
  end

  def get(path, params = {}, headers = {})
    request(:get, path, params: params, headers: headers)
  end

  def post(path, body = nil)
    request(:post, path, body: body&.to_json, headers: { "Content-Type" => "application/json" })
  end

  def text(path, accept:)
    request(:get, path, headers: { "Accept" => accept }, raw: true)
  end

  def inbox(top:, fields:, received: nil, oldest_first: false, page: {})
    get "me/mailFolders/inbox/messages", { "$top" => top, "$select" => fields, "$filter" => received_filter(received),
      "$orderby" => "receivedDateTime #{oldest_first ? "asc" : "desc"}" }.compact.merge(page)
  end

  def channel_posts(team_id, channel_id, replies: false)
    with_scope(Integration::Microsoft::Authorization::CHANNEL_MESSAGES)
      .get("teams/#{escape(team_id)}/channels/#{escape(channel_id)}/messages", { "$top" => CHANNEL_POSTS, "$expand" => ("replies" if replies) }.compact)
      .fetch("value").select { it["messageType"] == "message" && it["deletedDateTime"].nil? }
  rescue Integration::Microsoft::Authorization::ConsentRequired
    raise Integration::Microsoft::Error, "To read Teams channel messages, the company’s Microsoft 365 admin needs to give Foreman permission to read them (ChannelMessage.Read.All)"
  end

  def joined_teams
    get("me/joinedTeams", "$select" => "id,displayName").fetch("value").first(MAX_TEAMS).map do |team|
      team.merge("channels" => get("teams/#{escape(team["id"])}/channels", "$select" => "id,displayName,webUrl").fetch("value"))
    end
  end

  def download_from_signed_address(url, limit:)
    response = Integration::Microsoft.http(url).get(url)
    raise Integration::Microsoft::Error, "The file couldn’t be downloaded (#{response.status})" unless response.success?
    raise Integration::Microsoft::Error, "The file is too large to read" if response.body.bytesize > limit

    response.body
  rescue Faraday::Error
    raise Integration::Microsoft::Error, "The file couldn’t be downloaded"
  end

  private
    def received_filter(range)
      if range
        [ ("receivedDateTime ge #{range.begin.utc.iso8601}" if range.begin),
          ("receivedDateTime #{range.exclude_end? ? "lt" : "le"} #{range.end.utc.iso8601}" if range.end) ].compact.join(" and ").presence
      end
    end

    def escape(id)
      ERB::Util.url_encode(id.to_s)
    end

    def request(method, path, params: {}, body: nil, headers: {}, raw: false, retried: false)
      response = Integration::Microsoft.http(URL).run_request(method, path, body, headers.merge(
        "Authorization" => "Bearer #{@authorization.access_token(@scope)}", "Prefer" => %(outlook.timezone="#{Time.zone.name}", outlook.body-content-type="text")
      )) { it.params.update(params) }

      if response.status == 401 && !retried
        @authorization.expire(@scope)
        request(method, path, params: params, body: body, headers: headers, raw: raw, retried: true)
      elsif response.success? && raw
        response.body.to_s.dup.force_encoding(Encoding::UTF_8)
      elsif response.success?
        response.body.present? ? JSON.parse(response.body) : {}
      else
        raise Integration::Microsoft::Error.new(failure_message(response), data: graph_error(response))
      end
    rescue Faraday::Error, JSON::ParserError
      raise Integration::Microsoft::Error, "Microsoft 365 couldn’t be reached; try again in a little while"
    end

    def failure_message(response)
      detail = graph_error(response)&.dig("message")

      case response.status
      when 401 then "The Microsoft 365 session has ended; reconnect it on the Connections page"
      when 403 then "Microsoft 365 didn’t allow this#{": #{detail}" if detail}"
      when 404 then "Not found in Microsoft 365#{": #{detail}" if detail}"
      else "Microsoft 365 turned down the request (#{response.status})#{": #{detail}" if detail}"
      end
    end

    def graph_error(response)
      JSON.parse(response.body)["error"]
    rescue JSON::ParserError, TypeError
      nil
    end
end
