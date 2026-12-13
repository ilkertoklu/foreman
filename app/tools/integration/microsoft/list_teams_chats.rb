class Integration::Microsoft::ListTeamsChats < Integration::Microsoft::Tool
  include Teams

  def self.title = "List Teams chats"

  description "Lists one-on-one, group and meeting chats in Teams, most recent message first."

  def read_only? = true

  def execute
    chats = graph.get("me/chats", "$expand" => "members", "$orderby" => "lastMessagePreview/createdDateTime desc", "$top" => MESSAGES).fetch("value")
    return "There are no chats in Teams." if chats.empty?

    lines = chats.map do |chat|
      members = chat["members"].to_a.size
      "- #{CHAT_TYPES.fetch(chat["chatType"], "Chat")}: #{name_of_chat(chat)}#{" (#{members} people)" if members > 2} — #{chat["webUrl"]}\n  id: #{chat["id"]}"
    end
    "#{quantity(chats.size, "Teams chat")}, most recent first:\n#{lines.join("\n")}"
  end
end
