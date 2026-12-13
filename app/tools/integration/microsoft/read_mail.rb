class Integration::Microsoft::ReadMail < Integration::Microsoft::Tool
  def self.title = "Read email"

  description "Reads a whole email."
  parameter :id, description: "Email id from search_mail"

  def read_only? = true

  def execute(id:)
    message = graph.get("me/messages/#{escape(id)}", "$select" => "subject,from,toRecipients,ccRecipients,bccRecipients,receivedDateTime,body,webLink,hasAttachments,isDraft")

    <<~TEXT
      Subject: #{message["subject"]}
      From: #{person(message["from"])}
      To: #{people(message["toRecipients"])}
      #{"Cc: #{people(message["ccRecipients"])}\n" if message["ccRecipients"].present?}#{"Bcc: #{people(message["bccRecipients"])}\n" if message["bccRecipients"].present?}Date: #{time(message["receivedDateTime"])}#{"\nDraft" if message["isDraft"]}
      Link: #{message["webLink"]}#{attachments(id) if message["hasAttachments"]}

      #{message.dig("body", "content").to_s.strip}
    TEXT
  end

  private
    def attachments(id)
      files = graph.get("me/messages/#{escape(id)}/attachments", "$select" => "id,name,size,isInline").fetch("value").reject { it["isInline"] }
      "\nAttachments:\n#{files.map { "- #{it["name"]} (#{ActiveSupport::NumberHelper.number_to_human_size(it["size"].to_i)}) · attachment id: #{it["id"]}" }.join("\n")}" if files.any?
    end
end
