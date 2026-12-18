module Styleguide::Chats
  ANSWER = <<~MARKDOWN
    ## Summary

    **42 tickets** came in last week:

    1. Invoice questions
    2. Sign-in problems

    ### By channel

    | Channel | Tickets | Average reply |
    |---|---|---|
    | Email | 30 | 3 hours |
    | Phone | 12 | 20 minutes |

    ```sql
    SELECT channel, count(*) FROM tickets WHERE week = 47 GROUP BY channel;
    ```
  MARKDOWN

  STATUS_TITLES = { "responding" => "November invoices", "waiting_for_approval" => "Issue for November invoices", "failed" => "October invoices" }.freeze

  def conversation
    @conversation ||= start("Last week’s support tickets", project: budget).tap do |chat|
      ask chat, "Can you summarize last week’s support tickets?", file: "support-report.pdf"
      searched = call chat, connection("hubspot"), "search_tickets", { query: "last week" }, result: "Found 42 tickets: https://app.hubspot.example/tickets/47"
      read = call chat, connection("github"), "get_issue", { repository: "acme/support", number: 1042 }, result: "The invoice PDF won’t open"
      remembered = call chat, nil, Chat::RememberTool.tool_name, { content: "Finance manager; wants reports in dollars." }, result: "Saved."
      reader.memories.create!(chat: chat, tool_call_id: remembered.tool_call_id, content: "Finance manager; wants reports in dollars.")
      answer chat, ANSWER, calls: [ searched, read, remembered ],
        links: [ { url: "https://app.hubspot.example/tickets/47", title: "Last week’s tickets", from: searched.tool_call_id } ]
      ask chat, "Open a GitHub issue for the invoice problems."
      pending chat, connection("github"), "create_issue", { title: "The invoice PDF won’t open", body: "Harbor Foods can’t open the PDF of their November invoice." }
    end
  end

  def queued_message
    conversation.ruby_llm_queued_messages.create!(sender: reader, content: "Add the November invoices too.")
  end

  def chat_in(status)
    (@chats_in ||= {})[status] ||= start(STATUS_TITLES.fetch(status)).tap do |chat|
      ask chat, "Check the November invoices."
      pending chat, connection("github"), "create_issue", { title: "November invoices" } if status == "waiting_for_approval"
      chat.update!(status: status, reply_error: ("The model didn’t respond." if status == "failed"))
    end
  end

  def chat_waiting_on_others
    @chat_waiting_on_others ||= start("Quote prices", by: teammate, project: budget).tap do |chat|
      ask chat, "Prepare the quote."
      pending chat, teammate_drive, "share_file", { file: "2026 budget", email: "jordan.lee@example.com" }
    end
  end

  def withheld_answer
    @withheld_answer ||= start("Q3 sales", by: teammate, project: budget).tap do |chat|
      ask chat, "Summarize Q3 sales."
      found = call chat, teammate_drive, "search_files", { query: "Q3 sales" }, result: "2026 Q3 Sales Report"
      answer chat, "Sales grew **18%** in Q3.", calls: [ found ]
    end.messages.where(role: "assistant").last
  end

  def recent_chats
    reader.chats.conversations.unarchived.pinned_first.includes(:project, :pin).limit(7)
  end

  private
    def start(title, by: reader, project: nil, **attributes)
      account.chats.create!(creator: by, title: title, project: project, model: chat_model.id, provider: chat_model.provider, **attributes)
    end

    def chat_model
      @chat_model ||= account.default_chat_model || ChatModel.all.first
    end

    def teammate_drive
      @teammate_drive ||= connect(teammate, "google_drive")
    end

    def ask(chat, content, file: nil)
      chat.messages.create!(role: "user", content: content).tap do |message|
        message.attachments.attach(sample_blob(file)) if file
      end
    end

    def answer(chat, content, calls: [], links: [])
      chat.messages.create!(role: "assistant", content: content,
        sources: { "links" => links.map(&:stringify_keys), "calls" => calls.map(&:tool_call_id) })
    end

    def call(chat, connection, name, arguments, result: nil, sensitive: nil, decided_by: nil, denial_reason: nil, unasked: false, **attributes)
      tool_name = connection ? "#{connection.tool_prefix}_#{name}" : name
      message = chat.messages.create!(role: "assistant", content: "")
      message.ruby_llm_tool_calls.create!(tool_call_id: "call_#{SecureRandom.hex(4)}", name: tool_name, arguments: arguments, **attributes).tap do |tool_call|
        tool_call.update!(result: chat.messages.create!(role: "tool", content: result)) if result
        Decision::Request.create!(tool_call: tool_call, sensitive: sensitive) unless sensitive.nil?
        Decision::Verdict.create!(tool_call: tool_call, creator: decided_by, denial_reason: denial_reason) if decided_by
        Chat::UnaskedChange.create!(tool_call: tool_call) if unasked
      end
    end

    def pending(chat, connection, name, arguments, **attributes)
      chat.update!(status: "waiting_for_approval")
      call chat, connection, name, arguments, approval: "pending", sensitive: false, **attributes
    end

    def sample_blob(filename)
      ActiveStorage::Blob.create!(filename: filename, byte_size: 240.kilobytes, checksum: Digest::MD5.base64digest(filename),
        content_type: Marcel::MimeType.for(name: filename), metadata: { identified: true }, service_name: ActiveStorage::Blob.service.name)
    end
end
