module Styleguide::Agents
  INSTRUCTIONS = "Every Monday, find overdue invoices. Write one line per customer: the amount, how many days overdue, and the date of the last reminder. " \
    "Put anything over thirty days at the top and draft a reminder to accounting@acme.example, but ask me before sending it."

  def agent
    @agent ||= reader.agents.create!(name: "Invoice reminder", instructions: INSTRUCTIONS, project: budget, trigger: "schedule",
      frequency: "weekly", day_of_week: 1, time_of_day: "09:00", connections: [ connection("hubspot"), connection("google_drive") ]).tap do |agent|
      agent.approverships.create!(user: teammate)
      runs_of agent
    end
  end

  def quiet_agent
    @quiet_agent ||= reader.agents.create!(name: "Daily support summary", instructions: "Sum up the open support tickets every morning.",
      trigger: "schedule", frequency: "weekdays", time_of_day: "09:00")
  end

  def runs
    agent.runs.to_a
  end

  def timelines
    Chat::Timeline.for(runs)
  end

  private
    def runs_of(agent)
      run(agent, "failed", at: 11.days.ago, reply_error: "The model didn’t reply. Try again in a little while.") do |chat|
        call chat, connection("hubspot"), "search_contacts", { query: "overdue" }, result: "Error: HubSpot didn’t respond."
      end
      run(agent, "idle", at: 10.days.ago) do |chat|
        call chat, connection("hubspot"), "search_contacts", { query: "overdue" }, result: "Found 3 contacts."
        call chat, connection("hubspot"), "create_note", { note: "Reminder sent." }, approval: "approved", sensitive: false, decided_by: teammate, result: "Note added."
        account.credit_charges.create!(chat: chat, user: reader, amount: 0.84)
      end
      run(agent, "responding", at: 3.hours.ago, trigger: "manual", rehearsal: true) do |chat|
        call chat, connection("google_drive"), "search_files", { query: "invoice" }
      end
      run(agent, "waiting_for_approval", at: 1.hour.ago) do |chat|
        call chat, connection("hubspot"), "search_contacts", { query: "overdue" }, result: "Found 2 contacts."
        call chat, connection("google_drive"), "read_file", { file_id: "invoice-list" }, result: "November invoices"
        call chat, connection("hubspot"), "create_note", { note: "Reminder about an overdue invoice" }, approval: "pending", sensitive: false
      end
    end

    def run(agent, status, at:, trigger: "schedule", **attributes)
      start("#{agent.name} · #{I18n.l(at, format: "%B %-d, %H:%M")}", agent: agent, trigger: trigger, project: agent.project, created_at: at, **attributes).tap do |chat|
        chat.messages.create!(role: "user", content: "Run the task now. Trigger: #{trigger}.", created_at: at)
        yield chat
        chat.update!(status: status)
        agent.update!(last_run: chat)
      end
    end
end
