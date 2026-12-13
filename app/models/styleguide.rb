class Styleguide
  include Chats, Decisions, Agents

  SAMPLES = %i[ opened conversation agent quiet_agent change draft proposal question overdue_question server_question page_to_open connect_request
    change_for_others question_for_others server_question_for_others chat_waiting_on_others withheld_answer approved denied rehearsed ]

  attr_reader :identity, :account, :reader, :teammate, :colleague, :guest, :budget, :broken_connection

  def self.draw
    ActiveRecord::Base.transaction(requires_new: true) do
      styleguide = new
      Current.set(account: styleguide.account, identity: styleguide.identity, user: styleguide.reader) { yield styleguide }
      raise ActiveRecord::Rollback
    end
  end

  def initialize
    @identity = Identity.create!(email_address: "sarah@acme-sample.example")
    @account = Account.create_with_owner(name: "Acme", owner_identity: identity, owner_name: "Sarah Miller")
    Account.create_with_owner(name: "Globex", owner_identity: identity, owner_name: "Sarah Miller")
    account.update!(web_search_enabled: true)
    account.subscribe "standard", seats: 3, purchase: nil

    @reader = account.owners.sole
    @teammate = person "David Clark", "david@acme-sample.example"
    @colleague = person "Emma Brown", "emma@acme-sample.example"
    @guest = person "Olivia Davis", "olivia@client-sample.example", role: :guest
    @budget = account.projects.create!(creator: reader, name: "2026 budget", all_access: false, description: "The budget spreadsheets and the finance team that reads them.")
    budget.accesses.create!(user: teammate)

    @connections = %w[ github hubspot google_drive microsoft ].index_with { connect(reader, it) }
    connection("github").update!(signed_in_as: "sarah-miller")
    @broken_connection = connect(reader, "atlassian", broken_at: 1.day.ago, failure: "The authorization expired.")

    lay_out_the_desk
  end

  def connection(key)
    @connections.fetch(key)
  end

  def connections_by_integration
    reader.connections.connected.reject(&:custom?).index_by(&:integration_key)
  end

  def credit_limits
    renews_on = Date.current.next_month.beginning_of_month
    [ [ :account, 4_500, 25_000 ], [ :account, 995, 1_000 ], [ :account, 1_000, 1_000 ], [ :budget, 200, 200 ] ].map do |kind, spent, total|
      User::CreditUsage::Limit.new(kind: kind, spent: spent, total: total, renews_on: renews_on)
    end
  end

  def projects_listed
    agents, waiting = reader.agent_counts_by_project, reader.pending_decision_counts_by_project
    reader.visible_projects.hq_first.alphabetically.map { [ it, waiting.fetch(it.id, 0), agents.fetch(it.id, 0) ] }
  end

  def gallery
    Agent::RecipeGallery.new(reader)
  end

  def first_agent
    FirstAgent.new(reader, role: "software")
  end

  private
    def lay_out_the_desk
      SAMPLES.each { public_send it }
      STATUS_TITLES.each_key { chat_in it }
      reader.decision_snoozes.create!(tool_call: overdue_question.tool_call, snoozed_until: 2.hours.from_now)
    end

    def person(name, email_address, role: :member)
      account.users.create!(identity: Identity.create!(email_address: email_address), name: name, role: role)
    end

    def connect(user, key, **attributes)
      account.connections.create!(user: user, integration_key: key, status: "connected", **attributes)
    end
end
