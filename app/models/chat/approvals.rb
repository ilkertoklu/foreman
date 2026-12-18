module Chat::Approvals
  extend ActiveSupport::Concern

  DENIAL_REASON_LIMIT = 500

  def self.tool_label(tool_name, source:)
    if source
      "#{source.display_name} · #{source.tool_title(tool_name)}"
    else
      Chat::BuiltInTool.named(tool_name)&.label || ToolTitle.readable(tool_name) || tool_name
    end
  end

  def undecided_tool_calls
    tool_calls.where(tool_call_id: pending_questions.map { it.tool_call.id })
  end

  def deciders
    @deciders ||= (agent && (run? || borrowed_agent?) ? agent.deciders : User.where(id: creator_id)).to_a
  end

  def awaiting_decision_on?(tool_call)
    decision_on(tool_call).awaiting?
  end

  def awaiting_decision_from?(user)
    waiting_for_approval? && user.decides_in?(self) && undecided_tool_calls.any?
  end

  def awaiting_answer_on?(tool_call, question_id: nil)
    awaiting_decision_on?(tool_call) && decision_on(tool_call).question_unanswered? &&
      (question_id.blank? || pending_questions.any? { it.id == question_id })
  end

  def decide(tool_call, approved:, in_chat: false, reason: nil, by: creator, question_id: nil, draft: nil)
    if approved
      return false if answered_rather_than_approved?(tool_call)
      return false unless claim_decision(tool_call, by: by) { approve(as_edited(tool_call, draft)) }
    else
      decision = decision_on(tool_call)
      reason = reason.to_s.squish.first(DENIAL_REASON_LIMIT).presence
      question = question_on(tool_call, question_id) if decision.question_unanswered?
      kept = decision.server_question_waiting? ? reason || Chat::ServerQuestion::DECLINED : reason
      return false unless claim_decision(tool_call, by: by, reason: kept, question: question) { decline(question || tool_call, denial_note(tool_call, reason)) }
    end

    allow_in_chat(tool_call, by: by) if approved && in_chat && allowable_in_chat?(tool_call, by: by)
    decided
    true
  end

  def answer_on(tool_call, params, by:)
    question_id = params[:question_id]

    if !awaiting_answer_on?(tool_call, question_id: question_id) then :already_answered
    elsif answered_from?(tool_call, params, by: by) then :answered
    elsif awaiting_answer_on?(tool_call.reload, question_id: question_id) then :invalid
    else :already_answered
    end
  end

  def answer_question(tool_call, values, by:, question_id: nil)
    question = question_on(tool_call, question_id)
    answer = values if decision_on(tool_call).asked_person?
    !question.nil? && claim_decision(tool_call, by: by, question: question, answer: answer) { answer_if_it_fits(question, values) } && decided
  end

  def with_approved_edits(arguments)
    arguments.merge(approved_verdict&.argument_edits.to_h)
  end

  def with_approval_noted(result)
    approved = approved_verdict if result.is_a?(RubyLLM::MCP::Result) || result.is_a?(String)
    return result unless approved&.decided_by

    note = note_of_approval(approved)
    return "#{result}\n\n#{note}" if result.is_a?(String)

    content = result.text.empty? && result.structured ? [ { "type" => "text", "text" => JSON.generate(result.structured) } ] : Array(result.to_h["content"])
    RubyLLM::MCP::Result.new(result.to_h.merge("content" => [ *content, { "type" => "text", "text" => note } ]), result.ui_uri)
  end

  def tool_source(tool_name)
    creator.connections.detect { it.usable? && it.owns_tool?(tool_name) }
  end

  def tool_label(tool_name)
    Chat::Approvals.tool_label(tool_name, source: tool_source(tool_name))
  end

  protected
    def deciders_reading(tool_calls)
      if waiting_for_approval? && tool_calls.any? { awaiting_decision_on?(it) }
        deciders.select { accessible_to?(it) }
      else
        []
      end
    end

  private
    def decision_on(tool_call)
      Decision.new(tool_call, chat: self)
    end

    def answered_from?(tool_call, params, by:)
      if decision_on(tool_call).asked_person?
        Chat::Question.new(tool_call).answer(choice: params[:choice], text: params[:text], by: by)
      else
        Chat::ServerQuestion.new(tool_call, chat: self).answer(params[:answer], question_id: params[:question_id], by: by)
      end
    end

    def answer_if_it_fits(question, values)
      answer(question, values)
    rescue ArgumentError
      nil
    end

    def answered_rather_than_approved?(tool_call)
      decision = decision_on(tool_call)
      decision.asked_person? || decision.question_unanswered?
    end

    def as_edited(tool_call, draft)
      key = Decision.draft_text_key(tool_call, chat: self)
      text = draft.gsub("\r\n", "\n") if key && draft.is_a?(String)
      Decision::Verdict.find_by!(tool_call: tool_call).update!(argument_edits: { key => text }) if text.present? && text != tool_call.arguments[key]
      tool_call
    end

    def approved_verdict
      Decision::Verdict.find_by(tool_call: tool_calls.where(approval: "approved", tool_call_id: Current.tool_call_id)) if Current.tool_call_id
    end

    def note_of_approval(verdict)
      if verdict.argument_edits
        "#{verdict.decided_by.name} edited the text and approved this action. The tool ran after approval with this text:\n#{verdict.argument_edits.values.join("\n\n")}"
      else
        "#{verdict.decided_by.name} approved this action, and the tool ran after approval."
      end
    end

    def allow_in_chat(tool_call, by:)
      with_lock { update!(allowed_tool_names: (allowed_tool_names + [ tool_call.name ]).uniq) }
      approve_other_waiting_calls_to_the_same_tool(tool_call, by: by)
    end

    def approve_other_waiting_calls_to_the_same_tool(tool_call, by:)
      undecided_tool_calls.where(name: tool_call.name).each { |call| claim_decision(call, by: by) { approve(call) } }
    end

    def claim_decision(tool_call, by:, reason: nil, question: nil, answer: nil)
      return false if question.nil? && decision_on(tool_call).question_unanswered?

      claimed = transaction do
        raise ActiveRecord::Rollback unless record_decider(tool_call, by: by, reason: reason, question: question, answer: answer)
        raise ActiveRecord::Rollback if question && !asking?(question)
        yield
        raise ActiveRecord::Rollback unless ruby_llm_recorded_the_decision?(tool_call, question)
        true
      end
      tool_call.reload if claimed
      claimed.present?
    rescue RubyLLM::ToolCallRunningError, ActiveRecord::RecordNotUnique
      false
    end

    def record_decider(tool_call, by:, reason:, question:, answer:)
      verdict = Decision::Verdict.find_or_initialize_by(tool_call: tool_call)

      undecided_tool_calls.exists?(id: tool_call.id) && (question || verdict.decided_by_id.nil?) &&
        verdict.update!(decided_by: by, denial_reason: reason, answer: answer)
    end

    def ruby_llm_recorded_the_decision?(tool_call, question)
      question ? !asking?(question) : !undecided_tool_calls.exists?(id: tool_call.id)
    end

    def asking?(question)
      pending_questions.any? { it.id == question.id }
    end

    def denial_note(tool_call, reason)
      if decision_on(tool_call).question_unanswered? then reason
      elsif reason then "The person denied this: #{reason}"
      end
    end

    def question_on(tool_call, id = nil)
      questions = pending_questions.select { !it.approval? && it.tool_call.id == tool_call.tool_call_id }
      id ? questions.find { it.id == id.to_s } : questions.first
    end

    def decided
      if undecided_tool_calls.none?
        respond_later
        broadcast_turn
        Decision.broadcast_for(self)
      else
        broadcast_deciders
      end
      true
    end
end
