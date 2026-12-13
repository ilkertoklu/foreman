class Integration::Microsoft::CreateReplyDraft < Integration::Microsoft::Tool
  include Drafts

  def self.title = "Draft a reply"

  description "Drafts a reply to an email without sending it."
  parameter :id, description: "The ID of the email to reply to"
  parameter :body, description: "The reply in plain text"
  parameter :reply_all, type: "boolean", description: "Whether to reply to all recipients", required: false

  def execute(id:, body:, reply_all: false)
    drafted graph.post("me/messages/#{escape(id)}/#{reply_all ? "createReplyAll" : "createReply"}", comment: body)
  end
end
