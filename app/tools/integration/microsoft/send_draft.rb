class Integration::Microsoft::SendDraft < Integration::Microsoft::Tool
  def self.title = "Send draft"

  description "Sends a prepared draft. A sent email can't be taken back. Write the draft's recipients and subject exactly as you " \
    "read them with read_mail: the person sees them when approving, and the email isn't sent if they don't match the draft."
  parameter :id, description: "The draft's ID"
  parameter :to, description: "All of the draft's recipients (To, Cc and Bcc), separated by commas"
  parameter :subject, description: "The draft's subject"

  def execute(id:, to:, subject:)
    draft = graph.get("me/messages/#{escape(id)}", "$select" => "subject,toRecipients,ccRecipients,bccRecipients,isDraft")
    refuse "This email isn't a draft. Only drafts can be sent" unless draft["isDraft"]
    refuse "The draft's recipients or subject don't match what you wrote. Read it with read_mail and write them exactly. The email was not sent." unless draft_says?(draft, to:, subject:)

    graph.post("me/messages/#{escape(id)}/send")
    "Email sent."
  end

  private
    def draft_says?(draft, to:, subject:)
      addresses = %w[ toRecipients ccRecipients bccRecipients ].flat_map { Array(draft[it]) }.map { it.dig("emailAddress", "address").to_s.downcase }
      addresses.sort == to.to_s.downcase.split(/[,;]/).map(&:strip).compact_blank.sort && draft["subject"].to_s.squish == subject.to_s.squish
    end
end
