module Agent::Watching
  extend ActiveSupport::Concern

  WATCHED_TRIGGERS = %w[ outlook teams watch ].freeze

  included do
    belongs_to :watch_connection, class_name: "Connection", optional: true
    store_accessor :watch, :query, :team_id, :channel_id, :channel_name, :tool, :arguments, prefix: :watch

    with_options on: %i[ create update ] do
      validate :watch_is_complete, if: :watching?
      validate :watched_tool_fits, if: -> { triggered_by_watch? && (will_save_change_to_watch? || will_save_change_to_watch_connection_id? || will_save_change_to_trigger?) }
    end

    before_save -> { self.watched_keys = nil }, if: -> { triggered_by_watch? && (will_save_change_to_trigger? || watched_tool_changed?) }

    scope :watching, -> { where(trigger: WATCHED_TRIGGERS) }
  end

  def watching?
    trigger.in?(WATCHED_TRIGGERS)
  end

  def watch_channel
    Agent::TeamsChannels.choice(watch_team_id, watch_channel_id, watch_channel_name) if watch_channel_id.present?
  end

  def watch_channel=(value)
    self.watch_team_id, self.watch_channel_id, self.watch_channel_name = Agent::TeamsChannels.parse(value)
  end

  def microsoft_connection
    creator.connection_to("microsoft")
  end

  def watch_arguments_json
    watch_arguments.is_a?(Hash) ? (JSON.pretty_generate(watch_arguments) if watch_arguments.any?) : watch_arguments
  end

  def watch_arguments_json=(text)
    self.watch_arguments = text.blank? ? {} : (JSON.parse(text) rescue text)
  end

  def watch_summary
    if watches_preset?
      "#{Agent::WATCH_PRESETS.dig(watch_preset, :summary)}#{" (#{watch_query})" if watch_query.present?}"
    elsif triggered_by_watch?
      "When #{watch_connection&.tool_title(watch_tool) || watch_tool} shows something new in #{watch_connection&.display_name || "the connection"}#{" (#{watch_query})" if watch_query.present?}"
    elsif triggered_by_outlook?
      "When a new email arrives in Outlook#{" (#{watch_query})" if watch_query.present?}"
    else
      "When someone posts in #{watch_channel_name.presence ? "the #{watch_channel_name} channel" : "a channel"} in Teams#{" (#{watch_query})" if watch_query.present?}"
    end
  end

  private
    def watched_tool
      watch_connection.tool_named(watch_tool)
    end

    def watch_is_complete
      if triggered_by_outlook? || triggered_by_teams?
        errors.add :trigger, "needs Microsoft 365 connected first on the Connections page" unless microsoft_connection
        errors.add :watch_channel, "must be chosen" if triggered_by_teams? && (watch_team_id.blank? || watch_channel_id.blank?)
      elsif watches_preset?
        watch_preset_shortfalls.each { errors.add :watch_preset, it }
      elsif watch_preset.blank?
        errors.add :watch_connection_id, "must be chosen" unless creator.available_connections.exists?(id: watch_connection_id)
        errors.add :watch_tool, "must be chosen" if watch_tool.blank?
        errors.add :watch_arguments, "must be a JSON object, e.g. {\"status\": \"open\"}" unless watch_arguments.nil? || watch_arguments.is_a?(Hash)
      end
    end

    def watched_tool_fits
      return if errors.any? || watch_tool.blank?

      tool = watched_tool
      if tool.nil?
        errors.add :watch_tool, "isn’t in this connection"
      elsif !tool.read_only?
        errors.add :watch_tool, "must be a tool that only reads"
      elsif watches_preset?
        fit_watch_arguments_to tool
      end
    rescue *Upstream::FAILURES
      errors.add :watch_tool, "couldn’t be checked because the connection’s tool list didn’t load. Try again in a moment"
    end

    def watched_tool_changed?
      watch_connection_id_changed? || (watch_changed? && %w[ tool arguments ].any? { (watch_was || {})[it] != watch[it] })
    end
end
