module Agent::Polling
  extend ActiveSupport::Concern

  POLL_INTERVAL = 2.minutes
  TOOL_POLL_INTERVAL = 1.minute
  LONGEST_POLL = 5.minutes
  RUNS_PER_POLL = 10
  REMEMBERED_ITEM_KEYS = 1_000

  included do
    scope :due_to_poll, -> { active.watching.where(next_run_at: ..Time.current) }
  end

  class_methods do
    def poll_watched
      due_to_poll.find_each(&:poll_later)
    end
  end

  def poll_later
    Agent::PollJob.perform_later(self) if claim_poll
  end

  def hold_poll_until(time)
    update_column :next_run_at, time + LONGEST_POLL if polling?
  end

  def schedule_next_poll
    update_column :next_run_at, (triggered_by_watch? ? TOOL_POLL_INTERVAL : POLL_INTERVAL).from_now if polling?
  end

  def poll
    if polling?
      triggered_by_watch? ? poll_tool : poll_microsoft
      schedule_next_poll
    end
  end

  private
    def claim_poll
      self.class.where(id: id, next_run_at: next_run_at).update_all(next_run_at: LONGEST_POLL.from_now) == 1
    end

    def polling?
      watching? && !paused?
    end

    def poll_microsoft
      return if running?

      since = watched_at || created_at
      fetched = Agent::MicrosoftWatch.new(self).items_since(since)

      update_columns watched_at: [ since, *fetched.map(&:at) ].max, watch_error: nil
      start_watched_runs fetched.map(&:text).select { matches_query?(it) }
    rescue Integration::Microsoft::Error => error
      note_watch_failure error
      raise
    end

    def poll_tool
      return if running?

      connection = reload_watch_connection
      return note_watch_problem "The watched connection was deleted" unless connection
      return note_watch_problem "#{connection.display_name} is disconnected. Reconnect it on the Connections page" unless connection.usable?

      tool = watched_tool
      return note_watch_problem "#{connection.display_name} no longer has the #{watch_tool} tool" unless tool
      return note_watch_problem "#{watch_tool} can now make changes, so it can’t be watched" unless tool.read_only?

      result = tool.call(**watch_arguments.to_h.symbolize_keys)
      raise Agent::WatchFailed, "#{watch_tool} failed: #{result[:error].to_s.truncate(120)}" if result.is_a?(Hash)

      items = Agent::WatchedItems.new(result).to_a
      fresh = first_poll? ? [] : items.reject { it.key.in?(watched_keys) }

      update_columns watched_keys: (fresh.map(&:key) + items.map(&:key) + watched_keys.to_a).uniq.first(REMEMBERED_ITEM_KEYS), watch_error: nil
      start_watched_runs fresh.select { matches_query?(it.text) && aims_at_watched_branch?(it.text) }.map { "Tool: #{connection.display_name} · #{connection.tool_title(watch_tool)}\n\n#{it.text}" }
    rescue Agent::WatchFailed, *Upstream::FAILURES => error
      note_watch_failure error
      raise
    end

    def note_watch_failure(error)
      message = error.message.truncate(200)
      Rails.error.report(error) unless error.is_a?(Agent::WatchFailed) || message == watch_error
      note_watch_problem message
    end

    def note_watch_problem(message)
      update_column :watch_error, message
    end

    def first_poll?
      watched_keys.nil?
    end

    def start_watched_runs(inputs)
      if inputs.any? && !account.can_spend?(chat_model)
        account.notify_credits_exhausted unless chat_model&.free?
      else
        inputs.first(RUNS_PER_POLL).each { run_later(trigger: trigger, input: it) }
      end
    end

    def matches_query?(text)
      watch_query.blank? || text.downcase.include?(watch_query.to_s.downcase)
    end
end
