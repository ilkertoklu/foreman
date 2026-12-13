module Integration::Microsoft::Tool::Teams
  MESSAGES = 30
  MAX_MESSAGE_CHARACTERS = 2_000
  CHAT_TYPES = { "oneOnOne" => "One-on-one", "group" => "Group", "meeting" => "Meeting" }.freeze

  private
    def name_of_chat(chat)
      chat["topic"].presence || chat["members"].to_a.filter_map { it["displayName"] }.first(5).join(", ").presence || "(untitled)"
    end

    def ensure_named(actual, claimed, whose)
      refuse "#{whose} name is “#{actual}”, which doesn't match the name you wrote. Nothing was sent." unless actual.to_s.squish.casecmp?(claimed.to_s.squish)
    end

    def conversation(messages)
      messages.filter_map do |message|
        next if message["messageType"] != "message" || message["deletedDateTime"]

        author = message.dig("from", "user", "displayName") || message.dig("from", "application", "displayName") || "unknown"
        "[#{time(message["createdDateTime"])}] #{author}: #{Integration::Microsoft::ChatMessageText.new(message).to_s.truncate(MAX_MESSAGE_CHARACTERS)}"
      end
    end
end
