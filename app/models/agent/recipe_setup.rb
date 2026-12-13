class Agent::RecipeSetup
  Slot = Data.define(:key, :label, :microsoft_service, :candidates, :options, :picked) do
    def kind?
      candidates.many?
    end
  end

  TO_TRY = 6
  FOR_EVERYONE = %w[ morning_briefing inbox_triage email_reply_drafts meeting_request_slots tomorrows_calendar competitor_week ].freeze

  class << self
    def all_for(user)
      connected = user.available_connections.pluck(:integration_key)
      Agent::Recipe.all.map { new(user, it.key, connected: connected) }
    end

    def to_try_for(user)
      connected = user.available_connections.pluck(:integration_key)
      covered = Agent::Recipe.all.select { |recipe| recipe.needs_tools? && recipe.slots.all? { (it.integration_keys & connected).any? } }
      one_from_each_category = Agent::Recipe.categories.map { it.recipes.first }

      (covered.map(&:key) + FOR_EVERYONE + one_from_each_category.map(&:key)).uniq.first(TO_TRY).map { new(user, it, connected: connected) }
    end
  end

  attr_reader :user, :recipe
  delegate :key, to: :recipe

  def initialize(user, key, picks: {}, connected: nil)
    @user, @connected_keys = user, connected
    @recipe = Agent::Recipe.find(key)
    @picks = picks.to_h.to_h { |slot, tool| [ slot.to_s, tool.to_s ] }
  end

  def slots
    @slots ||= recipe.slots.each_with_object([]) do |slot, chosen|
      candidates = slot.integrations
      options = candidates.select(&:available?)
      chosen << Slot.new(key: slot.key, label: slot.label, microsoft_service: slot.microsoft_service, candidates: candidates, options: options,
        picked: pick_for(slot, options, chosen))
    end
  end

  def slots_each_tool_once
    slots.uniq { it.picked || it }
  end

  def choosable_slots
    slots.select { it.options.many? }
  end

  def picks
    slots.to_h { [ it.key, it.picked&.key ] }.compact
  end

  def tools
    slots.filter_map(&:picked).uniq
  end

  def missing_tools
    tools.reject { connected?(it) }
  end

  def unconnected_slots
    slots.reject { |slot| slot.options.any? { connected?(it) } }
  end

  def ready?
    unconnected_slots.none?
  end

  def connected?(integration)
    connected_keys.include?(integration.key)
  end

  def agent(answers = {})
    user.agents.new(recipe.agent_attributes(mailbox: picks["mailbox"])).tap do |agent|
      agent.connections = user.available_connections.where(integration_key: tools.map(&:key)) if tools.any?
      agent.assign_attributes(answers.to_h.symbolize_keys.slice(*asked))
    end
  end

  def asks_for_a_day?
    scheduled_agent.weekly?
  end

  def asks_for_a_time?
    scheduled_agent.runs_at_set_times?
  end

  def trigger
    recipe.trigger_attributes(picks["mailbox"])
  end

  def watch_preset
    Agent::WATCH_PRESETS[trigger["watch_preset"]]
  end

  def watch_inputs
    watch_preset.to_h[:inputs].to_h
  end

  def asked
    if asks_for_a_time? then asks_for_a_day? ? %i[ time_of_day day_of_week ] : %i[ time_of_day ]
    elsif watch_inputs.any? then %i[ watch_preset_inputs ]
    else []
    end
  end

  private
    def scheduled_agent
      @scheduled_agent ||= recipe.to_agent
    end

    def pick_for(slot, options, chosen)
      options.find { it.key == @picks[slot.key] } ||
        options.find { |option| chosen.any? { it.picked == option } } ||
        options.find { connected?(it) } ||
        options.max_by { |option| recipe.slots.count { option.key.in?(it.integration_keys) } }
    end

    def connected_keys
      @connected_keys ||= user.available_connections.pluck(:integration_key)
    end
end
