module ToolCallsHelper
  def tool_group_status(group, activity, chat)
    others = group.calls_beside_the_line.map { activity.decision_on(it) }
    return tool_call_status(others.first, chat, running: group.running?) if group.line.nil? && others.one?

    calls = others.map(&:tool_call)
    parts = []
    parts << tool_activity_status(group.line, asker: activity.asker) if group.line
    parts << "#{calls.count { it.result && !it.result.tool_error_message }} done" if calls.any? { it.result && !it.result.tool_error_message }
    parts << "#{others.count(&:denied?)} denied" if others.any?(&:denied?)
    parts << pluralize(calls.count { it.result&.tool_error_message }, "error") if calls.any? { it.result&.tool_error_message }
    parts << (group.running? ? "running…" : "didn’t finish") if others.any? { it.tool_call.result.nil? && !it.denied? }
    parts.uniq.join(" · ").presence || "didn’t finish"
  end

  def tool_call_title(tool_call, activity, chat, viewer: nil)
    activity.title_of(tool_call) || built_in_tool_title(tool_call.name, asker: activity.asker, viewer: viewer) ||
      chat.tool_source(tool_call.name)&.tool_title(tool_call.name) || chat.tool_label(tool_call.name)
  end

  def built_in_tool_title(tool_name, asker:, viewer:)
    if tool_name == Chat::SearchChatsTool.tool_name && asker && asker != viewer
      "Searched #{asker.name}’s chats"
    else
      Chat::BuiltInTool.named(tool_name)&.label
    end
  end

  def files_made_by(tool_call_ids, chat)
    Array(tool_call_ids).flat_map { made_files_of(chat)[it].to_a }
  end

  def made_files_of(chat)
    (@made_files_by_chat ||= {})[chat.id] ||= chat.made_files
  end

  def picture_shown_inline?(file)
    file.image? && BlobStreaming::INLINE_TYPES.include?(file.content_type)
  end

  def tool_call_fields(decision)
    if decision.tool_call.name == RubyLLM::CodeExecution.tool_name then []
    elsif decision.asked_person? then asked_question_fields(decision.question)
    else Decision.fields_of(decision.edited_arguments)
    end
  end

  def tool_call_answer(decision)
    if decision.asked_person? then decision.question.given_answer
    elsif decision.asked_to_connect? && decision.server_question_answered? then "Connected"
    end
  end

  def tool_call_input(decision)
    arguments = decision.tool_call.arguments

    if decision.tool_call.name == RubyLLM::CodeExecution.tool_name && arguments["code"].is_a?(String)
      arguments["code"]
    else
      JSON.pretty_generate(decision.edited_arguments)
    end
  end

  def tool_call_status(decision, chat, running: chat.responding?)
    if decision.asked_person?
      question_status(decision, running: running)
    elsif decision.server_question_declined?
      [ decided_by(decision, decision.asked_to_connect? ? "chose not to connect for now" : "closed it without answering") || "closed without an answer", decision.server_question_reason&.truncate(80, omission: "…") ].compact.join(" · ")
    elsif decision.denied?
      [ decided_by(decision, "denied") || "denied", decision.denial_reason&.truncate(80, omission: "…") ].compact.join(" · ")
    elsif decision.awaiting?
      "waiting for approval"
    else
      [ decided_by(decision, tool_call_verdict(decision)), tool_call_outcome(decision.tool_call, running: running) ].compact.join(" · ")
    end
  end

  def withheld_tool_call_status(decision, chat, asker:, status:, note:, running: chat.responding?)
    [ (tool_call_status(decision, chat, running: running) if status), ("only #{asker.name} sees the result" if note && !decision.denied?) ].compact.join(" · ").presence
  end

  def tool_call_verdict(decision)
    if decision.asked_to_connect? then "connected"
    elsif decision.server_question_answered? then "answered"
    else "approved"
    end
  end

  def decided_by(decision, verb)
    "#{decision.decided_by.name} #{verb}" if decision.decided_by
  end

  def tool_turns_of(chat, viewer = nil)
    (@tool_turns_by_chat ||= {})[[ chat.id, viewer&.id, viewer&.guest? ]] ||= Chat::ToolActivity::Turns.new(chat, viewer: viewer)
  end

  def message_partial_for(message, viewer)
    viewer&.guest? ? "messages/guest" : message.to_partial_path
  end

  def tool_activity_summary(activity, chat)
    groups = activity.groups
    shown = activity.lines.reject(&:withheld?)
    looked_up, read = shown.sum(&:looked_up), shown.sum(&:read)
    facts = [ (pluralize(looked_up, "search") if looked_up.positive?), (pluralize(read, "read") if read.positive?), ("ran code" if shown.any? { it.ran.positive? }) ].compact

    if groups.many? then [ "#{groups.size} tools used", *facts ].join(" · ")
    elsif facts == [ "ran code" ] then "Ran code"
    elsif facts.any? then [ groups.sole.name, *facts ].join(" · ")
    elsif activity.only_asked? then [ groups.sole.name, tool_group_status(groups.sole, activity, chat) ].join(" · ")
    elsif activity.only_connected? then connected_services_summary(activity)
    else "Used #{groups.sole.name}"
    end
  end

  def tool_activity_icon(activity)
    if activity.only_asked? then :circle_help
    elsif activity.only_connected? then :plug
    elsif activity.ran_code? && activity.searched_count.zero? && activity.read_count.zero? then :code
    else :search
    end
  end

  def tool_activity_status(line, asker: nil)
    return withheld_activity_status(line, asker) if line.withheld? && !line.busy?
    return code_activity_status(line) if line.runs?

    parts = []
    parts << pluralize(line.searched, "search") if line.searched.positive?
    parts << pluralize(line.queried, "query") if line.queried.positive?
    parts << pluralize(line.read, "read") if line.read.positive?
    parts << "nothing found" if line.nothing_found?
    parts << "searching…" if line.searching?
    parts << "querying…" if line.querying?
    parts << "reading…" if line.reading?

    if parts.any? then parts.join(", ")
    elsif line.failed.positive? then "unreachable"
    else "didn’t finish"
    end
  end

  def source_label(source)
    source.title.presence&.truncate(50, omission: "…") || url_label(source.url)
  end

  def answer_by_label(time)
    day = if time.to_date == Date.current then "today"
    elsif time.to_date == Date.tomorrow then "tomorrow"
    else l(time.to_date, format: "%B %-d")
    end
    "#{day} at #{l time, format: "%H:%M"}"
  end

  private
    def code_activity_status(line)
      parts = []
      parts << [ "ran", ("#{line.ran} times" if line.ran > 1) ].compact.join(" ") << "#{number_with_precision(line.seconds, precision: 1)} s" if line.ran.positive?
      parts << (line.failed > 1 ? "#{line.failed} errors" : "error") if line.failed.positive?
      parts << "running…" if line.running?
      parts.join(" · ").presence || "didn’t finish"
    end

    def withheld_activity_status(line, asker)
      done = if line.runs? then code_activity_status(line)
      elsif line.searched.positive? then "searched"
      elsif line.queried.positive? then "queried"
      elsif line.read.positive? then "read"
      elsif line.failed.positive? then "unreachable"
      else "didn’t finish"
      end
      "#{done} · only #{asker&.name || "the person who asked"} sees the result"
    end

    def tool_call_outcome(tool_call, running:)
      if tool_call.result then tool_call.result.tool_error_message ? "error" : "done"
      elsif running then "running…"
      else "didn’t finish"
      end
    end

    def connected_services_summary(activity)
      group = activity.groups.sole
      services = group.calls.all? { activity.reveals?(it) } ? group.calls.map { Integration.find(it.arguments["service"]).name }.uniq.to_sentence : group.name
      [ services, decided_by(activity.decision_on(group.calls.first), "connected") ].join(" · ")
    end

    def asked_question_fields(question)
      options = question.options.map { it.recommended? ? "#{it.label} (recommended)" : it.label }
      [ [ "Question", "question", question.text ], [ "Options", "options", options ],
        ([ "Reason", "reason", question.reason ] if question.reason),
        ([ "Answer by", "answer_by", answer_by_label(question.answer_by) ] if question.answer_by) ].compact
    end

    def question_status(decision, running:)
      result = decision.tool_call.result

      if decision.question_dismissed? then decided_by(decision, "closed it without answering") || "closed without an answer"
      elsif result then result.tool_error_message ? "couldn’t ask" : (decided_by(decision, "answered") || "answered")
      elsif decision.awaiting? then "waiting for your answer"
      elsif running then "asking…"
      else "went unanswered"
      end
    end

    def url_label(url)
      uri = URI.parse(url)
      [ uri.host, uri.path.presence&.truncate(40, omission: "…") ].compact.join
    rescue URI::InvalidURIError
      url.truncate(50, omission: "…")
    end
end
