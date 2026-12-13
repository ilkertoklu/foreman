class Integration::Microsoft::ReadTeamsChat < Integration::Microsoft::Tool
  include Teams

  def self.title = "Read Teams chat"

  description "Reads the latest messages in a Teams chat."
  parameter :chat_id, description: "Chat id from list_teams_chats"

  def read_only? = true

  def execute(chat_id:)
    chat = graph.get("chats/#{escape(chat_id)}", "$select" => "topic,chatType,webUrl")
    messages = graph.get("chats/#{escape(chat_id)}/messages", "$top" => MESSAGES, "$orderby" => "createdDateTime desc").fetch("value")
    lines = conversation(messages.reverse)

    "#{chat["topic"].presence || CHAT_TYPES.fetch(chat["chatType"], "Chat")} — #{chat["webUrl"]}\n\n#{lines.any? ? lines.join("\n") : "There are no messages in this chat."}"
  end
end
