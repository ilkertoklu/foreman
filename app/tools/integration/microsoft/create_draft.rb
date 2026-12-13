class Integration::Microsoft::CreateDraft < Integration::Microsoft::Tool
  include Drafts

  def self.title = "Draft an email"

  description "Drafts a new email in Outlook without sending it."
  parameter :to, description: "Recipient addresses, separated by commas"
  parameter :subject
  parameter :body, description: "Plain-text body"
  parameter :cc, description: "Cc recipients, separated by commas", required: false

  def execute(to:, subject:, body:, cc: nil)
    drafted graph.post("me/messages", subject: subject, body: { contentType: "Text", content: body }, toRecipients: recipients(to), ccRecipients: recipients(cc))
  end
end
