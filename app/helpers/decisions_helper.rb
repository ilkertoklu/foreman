module DecisionsHelper
  def decisions_waiting_count
    @decisions_waiting_count ||= Current.user.decisions_waiting_count
  end

  def decisions_waiting_sentence(queue)
    waiting, snoozed = queue.now.size, queue.snoozed.size
    later = "#{pluralize(snoozed, "snoozed decision")} will come back when the snooze ends." if snoozed.positive?

    if waiting.positive?
      safe_join([ tag.mark(pluralize(waiting, "decision"), class: "mark"), " #{waiting == 1 ? "is" : "are"} waiting for you.", (" #{later}" if later) ].compact)
    else
      later || "Nothing is waiting for you right now."
    end
  end

  def decision_view_path(decision, view)
    decisions_path(selected: decision&.id, view: (view unless view == Decision::Queue::VIEWS.first))
  end
end
