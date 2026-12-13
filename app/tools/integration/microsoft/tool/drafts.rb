module Integration::Microsoft::Tool::Drafts
  private
    def drafted(draft)
      recipients = Array(draft["toRecipients"]) + Array(draft["ccRecipients"]) + Array(draft["bccRecipients"])
      "The draft is ready in Outlook's Drafts folder; it was not sent. Subject: #{draft["subject"]} — #{draft["webLink"]}\n" \
        "Recipients: #{recipients.map { it.dig("emailAddress", "address") }.join(", ")}\nid: #{draft["id"]}"
    end
end
