class Integration::Microsoft::SendTeamsChatMessage < Integration::Microsoft::Tool
  include Teams

  def self.title = "Send to Teams chat"

  description "Sends a message to a Teams chat. Everyone in the chat sees it right away. Write the chat's name " \
    "exactly as list_teams_chats gives it: the person sees it when approving, and nothing is sent if it doesn't match."
  parameter :chat_id, description: "Chat id"
  parameter :chat_name, description: "The chat's name as list_teams_chats gives it"
  parameter :message, description: "The message as plain text"

  def execute(chat_id:, chat_name:, message:)
    chat = graph.get("chats/#{escape(chat_id)}", "$expand" => "members")
    ensure_named name_of_chat(chat), chat_name, "This chat's"

    graph.post("chats/#{escape(chat_id)}/messages", body: { contentType: "text", content: message })
    "Message sent to the Teams chat."
  end
end
