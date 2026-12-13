class Agent::MicrosoftWatch
  MAIL_FIELDS = "id,subject,from,toRecipients,receivedDateTime,body,webLink,hasAttachments"

  Item = Data.define(:at, :text)

  def initialize(agent)
    @agent = agent
  end

  def items_since(time)
    @agent.triggered_by_outlook? ? mail_since(time) : posts_since(time)
  end

  private
    def graph
      connection = @agent.microsoft_connection or raise Integration::Microsoft::Error, "Microsoft 365 isn’t connected"
      Integration::Microsoft::Graph.new(connection.authorization)
    end

    def mail_since(time)
      graph.inbox(received: received_after(time), oldest_first: true, top: Agent::RUNS_PER_POLL, fields: MAIL_FIELDS).fetch("value").map do |message|
        from = message.dig("from", "emailAddress").to_h
        Item.new at: Time.zone.parse(message["receivedDateTime"]), text: <<~TEXT
          From: #{[ from["name"], ("<#{from["address"]}>" if from["address"]) ].compact.join(" ")}
          To: #{Array(message["toRecipients"]).map { it.dig("emailAddress", "address") }.join(", ")}
          Subject: #{message["subject"]}
          Date: #{Time.zone.parse(message["receivedDateTime"]).strftime("%Y-%m-%d %H:%M")}
          Link: #{message["webLink"]}
          Email ID: #{message["id"]}#{" (has attachments; list them with read_mail and read them with read_mail_attachment)" if message["hasAttachments"]}

          #{message.dig("body", "content").to_s.strip}
        TEXT
      end
    end

    # Graph stamps mail to the whole second, so the next second on is everything after the last mail seen.
    def received_after(time)
      (time + 1.second)..
    end

    def posts_since(time)
      posts = graph.channel_posts(@agent.watch_team_id, @agent.watch_channel_id).select { Time.zone.parse(it["createdDateTime"]) > time }

      posts.sort_by { it["createdDateTime"] }.map do |post|
        author = post.dig("from", "user", "displayName") || post.dig("from", "application", "displayName") || "unknown"
        Item.new at: Time.zone.parse(post["createdDateTime"]), text: <<~TEXT
          Channel: #{@agent.watch_channel_name}
          Author: #{author}
          Date: #{Time.zone.parse(post["createdDateTime"]).strftime("%Y-%m-%d %H:%M")}
          Link: #{post["webUrl"]}
          Post ID: #{post["id"]} (to reply, pass it to post_teams_channel_message as reply_to)

          #{Integration::Microsoft::ChatMessageText.new(post)}
        TEXT
      end
    end
end
