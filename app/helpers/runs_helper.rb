module RunsHelper
  RUN_TRIGGER_MARKS = {
    "manual" => :play, "schedule" => :clock, "webhook" => :webhook, "email" => :mail,
    "outlook" => :outlook, "teams" => :teams, "teams_mention" => :teams, "watch" => :eye
  }.freeze

  BUILT_IN_SOURCE_ICONS = { "Web" => :search }.freeze

  DECISION_STATES = { approved: "approved", denied: "denied", waiting: "waiting" }.freeze
  DECIDED_BY = { approved: "approved", denied: "denied" }.freeze

  CHANGE_STATES = { done: "done without asking", running: "in progress…", failed: "couldn’t be done", unfinished: "not finished" }.freeze

  def change_state_name(state)
    CHANGE_STATES.fetch(state)
  end

  def run_decision_state(decision)
    decision.decider && DECIDED_BY[decision.state] ? "#{decision.decider} #{DECIDED_BY[decision.state]}" : DECISION_STATES.fetch(decision.state)
  end

  def run_start(message)
    if message.starts_run?
      trigger = message.chat.trigger
      [ brand_logo_or_icon(RUN_TRIGGER_MARKS.fetch(trigger)),
        [ Chat::TRIGGER_EVENTS.fetch(trigger), l(message.created_at, format: "%B %-d, %H:%M"), ("Rehearsal" if message.chat.rehearsal?) ].compact.join(" · ") ]
    end
  end

  def run_line_state(line)
    if line.busy? then :busy
    elsif line.all_failed? then :failed
    else :done
    end
  end

  def run_note(run, timeline)
    outcome = run_outcome(run, timeline)
    outcome unless run.responding? || run.waiting_for_approval? || timeline.stopped? || outcome == "Done"
  end

  def run_trigger_event(timeline)
    trigger = timeline.run.trigger

    if (connection = timeline.watched_connection)
      [ integration_logo(connection.integration), "#{connection.display_name} · new item" ]
    else
      [ brand_logo_or_framed_icon(RUN_TRIGGER_MARKS.fetch(trigger), aria: { hidden: true }), Chat::TRIGGER_EVENTS.fetch(trigger) ]
    end
  end

  def run_step_logo(line, timeline, icon_name: BUILT_IN_SOURCE_ICONS.fetch(line.name, :wrench))
    if (connection = timeline.connection_named(line.name))
      integration_logo(connection.integration)
    else
      framed_icon icon_name, aria: { hidden: true }
    end
  end

  def run_outcome(run, timeline)
    if run.failed? then run.reply_error.presence || "Failed"
    elsif timeline.stopped? then "Stopped"
    elsif run.idle?
      if run.rehearsal? then "Rehearsal finished, nothing changed"
      elsif timeline.approved? then "Done after approval"
      else "Done"
      end
    else "Waiting"
    end
  end
end
