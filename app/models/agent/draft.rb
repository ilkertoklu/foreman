class Agent::Draft
  class Failed < StandardError; end

  DESCRIPTION_LIMIT = 2_000
  DRAFTABLE_TRIGGERS = %w[ manual schedule email watch ].freeze
  FIELD_RULES = <<~RULES
    - name: a short name in English (at most 6 words).
    - instructions: the task for the agent, in English, step by step, as if explaining it to a colleague. Say what the incoming
      data is, what to look at, and how to sum up the result. If it will make changes, say plainly what it will change.
    - trigger: one of the listed values, depending on when the work should happen. If a time or day was mentioned, schedule;
      if it should happen when something new appears in a tool, watch; if unsure, manual.
    - for schedule, frequency and time_of_day (HH:MM; several times a day separated by commas: 09:00, 14:30); day_of_week
      if weekly (0 Sunday … 6 Saturday), day_of_month if monthly (1–28), interval_minutes if every few minutes (15, 20 or 30).
    - for watch, watch_preset; if none in the list fits, leave it empty and set trigger to manual.
    - project_id and connection_ids only from the lists below; empty if not needed.
    - delivery: where the result goes; email unless the person said otherwise.
  RULES

  def initialize(user, description = nil)
    @user, @description = user, description.to_s.strip.first(DESCRIPTION_LIMIT)
  end

  def to_agent
    raise Failed, "Describe what the agent should do in a few sentences." if @description.blank?

    agent_from suggestion
  end

  def agent_from(data)
    @user.agents.new(attributes_from(data.to_h.stringify_keys))
  end

  def unreachable_in(data)
    data = data.to_h.stringify_keys
    if data["project_id"].present? && projects.none? { it.id == data["project_id"] }
      "project_id #{data["project_id"]} isn’t one of the projects this person can use."
    elsif (unknown = Array(data["connection_ids"]) - connections.map(&:id)).any?
      "#{unknown.join(", ")} in connection_ids isn’t one of this person’s connected tools."
    end
  end

  def choices
    <<~TEXT
      Projects they can use (project_id: name):
      #{projects.map { "- #{it.id}: #{it.name}#{" — #{it.description.to_s.squish.truncate(120)}" if it.description.present?}" }.join("\n").presence || "(none)"}

      Their connected tools (for connection_ids, id: name — description):
      #{connections.map { "- #{it.id}: #{it.display_name} — #{it.integration.description}" }.join("\n").presence || "(none)"}

      Ready-made watch options (watch_preset): #{watch_presets.map { "#{it} (#{Agent::WATCH_PRESETS.dig(it, :name)})" }.join(", ").presence || "(none)"}
      Result destinations (delivery): #{Agent.deliveries.keys.join(", ")}
    TEXT
  end

  def properties
    {
      name: { type: "string" },
      instructions: { type: "string" },
      trigger: { type: "string", enum: DRAFTABLE_TRIGGERS },
      frequency: { type: "string", enum: Agent.frequencies.keys },
      time_of_day: { type: "string" },
      day_of_week: { type: "integer" },
      day_of_month: { type: "integer" },
      interval_minutes: { type: "integer", enum: Agent::Scheduled::INTERVALS },
      watch_preset: { type: "string", enum: watch_presets + [ "" ] },
      project_id: { type: [ "integer", "null" ] },
      connection_ids: { type: "array", items: { type: "integer" } },
      delivery: { type: "string", enum: Agent.deliveries.keys }
    }
  end

  def schema
    {
      type: "object", additionalProperties: false,
      required: %w[ name instructions trigger frequency time_of_day day_of_week day_of_month interval_minutes watch_preset project_id connection_ids delivery ],
      properties: properties
    }
  end

  def account
    @user.account
  end

  private
    def suggestion
      model = ChatModel.find_or_default_for(@user, nil) or raise Failed, ChatModel::NONE_AVAILABLE
      raise Failed, "The account is out of credits. The account owner can add more on the Billing page." unless account.can_spend?(model)
      raise Failed, "You’ve reached your monthly credit limit. The account owner can raise the monthly limit per person on the Billing page." if !model.free? && @user.over_budget?

      response = account.charge_usage_to(@user, workflow: "agent_draft") { AgentDraftAgent.chat(draft: self, model: model.id, provider: model.provider).ask(prompt) }
      response.parsed.to_h
    rescue *Upstream::FAILURES, JSON::ParserError
      raise Failed, "Couldn’t write a draft. Try again in a moment, or fill in the form yourself."
    end

    def prompt
      <<~TEXT
        The work the person described:
        #{@description}

        #{choices}
      TEXT
    end

    def attributes_from(data)
      trigger = data["trigger"].presence_in(DRAFTABLE_TRIGGERS) || "manual"
      watch_preset = data["watch_preset"].presence_in(watch_presets) if trigger == "watch"
      trigger = "manual" if trigger == "watch" && watch_preset.nil?

      {
        name: data["name"].to_s.squish.truncate(80).presence,
        instructions: data["instructions"].to_s.strip.presence || @description,
        trigger: trigger,
        frequency: data["frequency"].presence_in(Agent.frequencies.keys),
        time_of_day: (data["time_of_day"] if data["time_of_day"].to_s.split(/,\s*/).then { it.any? && it.size <= Agent::Scheduled::MAX_TIMES && it.all?(Agent::Scheduled::TIME) }),
        day_of_week: (data["day_of_week"] if (0..6).cover?(data["day_of_week"])),
        day_of_month: (data["day_of_month"] if Agent::Scheduled::DAYS_OF_MONTH.cover?(data["day_of_month"])),
        interval_minutes: data["interval_minutes"].presence_in(Agent::Scheduled::INTERVALS),
        watch_preset: watch_preset,
        project_id: (data["project_id"] if projects.map(&:id).include?(data["project_id"])),
        connection_ids: Array(data["connection_ids"]) & connections.map(&:id),
        delivery: data["delivery"].presence_in(Agent.deliveries.keys) || "email"
      }.compact
    end

    def watch_presets
      Agent::WATCH_PRESETS.select { |_, preset| connections.any? { it.integration_key == preset[:integration] } }.keys
    end

    def projects
      @projects ||= @user.visible_projects.alphabetically.to_a
    end

    def connections
      @connections ||= @user.available_connections.alphabetically.to_a
    end
end
