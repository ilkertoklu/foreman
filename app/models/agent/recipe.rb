class Agent::Recipe
  Slot = Data.define(:key, :label, :microsoft_service, :integration_keys) do
    def integrations
      integration_keys.map { Integration.find(it) }
    end
  end

  Category = Data.define(:key, :name, :persona) do
    def recipes
      Agent::Recipe.in(self)
    end

    def integrations
      recipes.flat_map(&:slots).flat_map(&:integration_keys).uniq.map { Integration.find(it) }
    end
  end

  CATALOG = YAML.load_file(Rails.root.join("config/recipes.yml")).freeze

  SLOTS = CATALOG.fetch("slots").to_h do |key, slot|
    [ key, Slot.new(key: key, label: slot.fetch("label"), microsoft_service: slot["microsoft_service"], integration_keys: slot.fetch("integrations")) ]
  end.freeze

  CATEGORIES = CATALOG.fetch("categories").to_h { |key, category| [ key, Category.new(key: key, name: category.fetch("name"), persona: category.fetch("persona")) ] }.freeze

  NEW_MAIL_TRIGGERS = {
    "gmail" => { "trigger" => "watch", "watch_preset" => "gmail" },
    "microsoft" => { "trigger" => "outlook" }
  }.freeze

  NEW_MAIL_NAME = "New email"

  AGENT_ATTRIBUTES = %w[ name instructions trigger watch_preset frequency day_of_week day_of_month time_of_day web_search delivery ].freeze

  class << self
    def all
      @all ||= CATALOG.fetch("recipes").map { |key, attributes| new(key, attributes) }.freeze
    end

    def find(key)
      find_by(key: key) or raise ActiveRecord::RecordNotFound, "No recipe #{key.inspect}"
    end

    def find_by(key:)
      @by_key ||= all.index_by(&:key)
      @by_key[key.to_s]
    end

    def in(category)
      all.select { it.category == category }
    end

    def categories
      CATEGORIES.values
    end
  end

  attr_reader :key, :category, :name, :summary, :instructions, :slots, :trigger, :watch_preset

  def initialize(key, attributes)
    @key, @attributes = key, attributes.freeze
    @category = CATEGORIES.fetch(attributes.fetch("category"))
    @slots = SLOTS.values_at(*attributes.fetch("slots", []))
    @name, @summary, @instructions, @trigger, @watch_preset = attributes.values_at("name", "summary", "instructions", "trigger", "watch_preset")
  end

  def needs_tools?
    slots.any?
  end

  def trigger_name
    case trigger
    when "schedule" then timetable.summary
    when "watch" then Agent::WATCH_PRESETS.dig(watch_preset, :name)
    when "new_mail" then NEW_MAIL_NAME
    else Agent::TRIGGER_CHOICES.fetch(trigger).label
    end
  end

  def timetable
    Agent::Timetable.new(**@attributes.slice("frequency", "day_of_week", "day_of_month", "time_of_day").symbolize_keys)
  end

  def to_agent(mailbox: nil)
    Agent.new(agent_attributes(mailbox: mailbox))
  end

  def agent_attributes(mailbox: nil)
    @attributes.slice(*AGENT_ATTRIBUTES).merge(trigger_attributes(mailbox))
  end

  def trigger_attributes(mailbox = nil)
    if triggered_by_new_mail?
      NEW_MAIL_TRIGGERS.fetch(mailbox.presence_in(NEW_MAIL_TRIGGERS.keys) || "gmail")
    else
      @attributes.slice("trigger", "watch_preset")
    end
  end

  private
    def triggered_by_new_mail?
      trigger == "new_mail"
    end
end
