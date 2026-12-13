class TeamsBot::Activity
  def initialize(json)
    @json = json
  end

  def message?
    @json["type"] == "message"
  end

  def bot_added_to_personal_chat?
    @json["type"] == "conversationUpdate" && personal? && Array(@json["membersAdded"]).any? { it["id"] == bot_id }
  end

  def personal?
    @json.dig("conversation", "conversationType") == "personal"
  end

  def first_delivery?
    Rails.cache.write("teams_bot/activities/#{conversation_id}/#{id}", true, unless_exist: true, expires_in: 1.day)
  end

  def mentions_bot?
    bot_mentions.any?
  end

  def id
    @json["id"]
  end

  def service_url
    @json["serviceUrl"]
  end

  def conversation_id
    @json.dig("conversation", "id")
  end

  def tenant_id
    @json.dig("conversation", "tenantId") || @json.dig("channelData", "tenant", "id")
  end

  def sender_id
    @json.dig("from", "aadObjectId")
  end

  def sender_account_id
    @json.dig("from", "id")
  end

  def sender_name
    @json.dig("from", "name").presence || "Someone"
  end

  def channel_id
    @json.dig("channelData", "channel", "id") || @json.dig("channelData", "teamsChannelId")
  end

  def text
    bot_mentions.reduce(@json["text"].to_s) { |text, mention| text.gsub(mention, " ") }.strip
  end

  private
    def bot_id
      @json.dig("recipient", "id")
    end

    def bot_mentions
      Array(@json["entities"]).select { it["type"] == "mention" && it.dig("mentioned", "id") == bot_id }.map { it["text"].to_s }.compact_blank
    end
end
