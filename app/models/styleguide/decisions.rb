module Styleguide::Decisions
  def change
    decision("Open an issue for the invoice problem") do |chat|
      pending chat, connection("github"), "create_issue", { title: "Invoice PDF won’t open", body: "Harbor Foods can’t open the PDF of their November invoice. Let’s generate it again and send it." }
    end
  end

  def change_for_others
    decision("Share the budget file", by: teammate) do |chat|
      pending chat, teammate_drive, "share_file", { file: "2026 budget", email: "olivia.davis@example.com" }
    end
  end

  def draft
    decision("Send today’s decisions to Mark") do |chat|
      pending chat, connection("microsoft"), "send_mail", { to: "mark@example.com", subject: "Today’s decisions",
        body: "Hi Mark, here’s what we decided today: the North branch opens on January 15, and Olivia will update the sign quote by Friday." }
    end
  end

  def proposal
    decision("An agent for unanswered emails") do |chat|
      pending chat, nil, Chat::ProposeAgentTool.tool_name, { name: "Unanswered emails", trigger: "schedule", frequency: "weekly", day_of_week: 5, time_of_day: "16:00",
        instructions: "Every Friday, find the customer emails nobody has answered and write a short list.", connection_ids: [ connection("microsoft").id ], delivery: "email" }
    end
  end

  def question
    decision("Hotel receipt") do |chat|
      pending chat, nil, Chat::AskPersonTool.tool_name, { question: "Which expense category should this receipt go under?", recommended: 0,
        reason: "The seller is a hotel, but the items on the receipt are a dinner.", answer_by: 1.day.from_now.change(hour: 17).iso8601,
        options: [ { label: "Meals", then: "The receipt is filed under Meals." }, { label: "Lodging", then: "The receipt is filed under Lodging." } ] }
    end
  end

  def overdue_question
    decision("Invoice date") do |chat|
      pending chat, nil, Chat::AskPersonTool.tool_name, { question: "Which date should the invoice carry?", recommended: 0, answer_by: 2.days.ago.change(hour: 17).iso8601,
        options: [ { label: "Today’s date" }, { label: "The order date" } ] }
    end
  end

  def question_for_others
    decision("Quote price", by: teammate) do |chat|
      pending chat, nil, Chat::AskPersonTool.tool_name, { question: "Which price should the quote go out with?", recommended: 0, answer_by: 1.day.ago.change(hour: 17).iso8601,
        options: [ { label: "The list price" }, { label: "The promotional price" } ] }
    end
  end

  def server_question(by: reader)
    decision(by == reader ? "Customer request" : "Globex request", by: by) do |chat|
      asked chat, by == reader ? connection("github") : teammate_github, "create_issue", { title: "Shipping delay" },
        message: "Which customer is this issue for?",
        requestedSchema: { type: "object", required: %w[ customer ], properties: {
          customer: { type: "string", title: "Customer", enum: [ "Harbor Foods", "Bayside Textiles" ] },
          copies: { type: "integer", title: "Copies", default: 1 },
          urgent: { type: "boolean", title: "Urgent" },
          labels: { type: "array", title: "Labels", description: "Which queues the issue shows up in.", items: { enum: %w[ Billing Refunds ] } } } }
    end
  end

  def server_question_for_others
    server_question by: teammate
  end

  def page_to_open
    decision("GitHub sign-in") do |chat|
      asked chat, connection("github"), "create_issue", { title: "Shipping delay" },
        mode: "url", message: "Sign in to connect your account", url: "https://github.example/login/device?request=7f3a91"
    end
  end

  def connect_request
    decision("Merge requests in GitLab") do |chat|
      asked chat, nil, Chat::ConnectServiceTool.tool_name, { service: "gitlab" },
        mode: "url", message: "This needs a GitLab connection", url: "https://foreman.example/connections/gitlab"
    end
  end

  def approved
    decided("Planning meeting", { title: "Planning meeting", body: "December 1 at 10:00, North branch. Attendees: Olivia, Mark." },
      approval: "approved", result: "Opened issue #1043.")
  end

  def denied
    decided("Old issue", { number: 1042 }, name: "delete_issue", approval: "denied", denial_reason: "Let’s talk it over with the team first.", sensitive: true)
  end

  def rehearsed
    decided("Issue cleanup", { number: 1042 }, name: "delete_issue", rehearsal: true, unasked: true, sensitive: true)
  end

  def decision_queue
    @decision_queue ||= Decision::Queue.new(reader)
  end

  def opened
    @opened ||= decision("Shipment tracking") do |chat|
      pending chat, connection("github"), "create_issue", { title: "Wrong tracking number" }
    end
  end

  private
    def decision(title, by: reader)
      (@decisions ||= {})[title] ||= begin
        chat = start(title, by: by, project: (budget unless by == reader))
        ask chat, title
        Decision.new(yield(chat).tap { it.update!(created_at: waited) })
      end
    end

    def waited
      @waited = (@waited || 3.hours) - 13.minutes
      @waited.ago
    end

    def asked(chat, connection, name, arguments, **question)
      chat.update!(status: "waiting_for_approval")
      call chat, connection, name, arguments, mcp_state: { "requests" => [ { "key" => "ask", "params" => question.deep_stringify_keys } ] }
    end

    def decided(title, arguments, name: "create_issue", result: nil, rehearsal: false, **attributes)
      (@decided ||= {})[title] ||= start(title, rehearsal: rehearsal).then do |chat|
        ask chat, title
        Decision.new(call(chat, connection("github"), name, arguments, result: result, decided_by: reader, **attributes), chat: chat)
      end
    end

    def teammate_github
      @teammate_github ||= connect(teammate, "github")
    end
end
