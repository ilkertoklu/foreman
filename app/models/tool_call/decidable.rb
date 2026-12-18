module ToolCall::Decidable
  extend ActiveSupport::Concern

  included do
    has_one :verdict, class_name: "Decision::Verdict", foreign_key: :tool_call_id
    has_one :decision_request, class_name: "Decision::Request", foreign_key: :tool_call_id
    has_one :unasked_change, class_name: "Chat::UnaskedChange", foreign_key: :tool_call_id

    delegate :decided_by, :decided_by_id, :denial_reason, :answer, :argument_edits, to: :verdict, allow_nil: true

    scope :approved, -> { where(approval: "approved") }
    scope :undecided, -> { where(result_id: nil).where(<<~SQL) }
      ruby_llm_tool_calls.approval = 'pending' OR EXISTS (
        SELECT 1 FROM json_each(ruby_llm_tool_calls.mcp_state, '$.requests') AS request
        WHERE json_extract(request.value, '$.response') IS NULL)
    SQL
  end

  def pending? = approval == "pending"
  def approved? = approval == "approved"
  def denied? = approval == "denied"
  def decided? = approved? || denied?

  def awaiting_decision?
    result_id.nil? && (pending? || question_unanswered?)
  end

  def question_unanswered?
    requests.any? { it["response"].nil? }
  end

  def sensitive
    decision_request&.sensitive
  end

  def rehearsed?
    unasked_change.present? && message.chat.rehearsal?
  end

  def changed_without_asking?
    unasked_change.present? && !message.chat.rehearsal?
  end

  def edited_arguments
    arguments.merge(argument_edits.to_h)
  end

  def asked_person? = name == Chat::AskPersonTool.tool_name
  def asked_to_connect? = name == Chat::ConnectServiceTool.tool_name
  def proposed_agent? = name == Chat::ProposeAgentTool.tool_name

  def question_dismissed?
    asked_person? && (result ? result.content.to_s.start_with?(Chat::Question::DISMISSED) : decided_by_id.present? && answer.nil?)
  end

  def server_question_waiting?
    asked_by_a_server? && question_unanswered?
  end

  def server_question_declined?
    asked_by_a_server? && !denied? && decided_by_id.present? && denial_reason.present?
  end

  def server_question_answered?
    asked_by_a_server? && approval.nil? && decided_by_id.present? && denial_reason.nil?
  end

  def server_question_reason
    denial_reason unless denial_reason == Chat::ServerQuestion::DECLINED
  end

  def signed_decision?
    !asked_person? && !server_question_waiting? &&
      (decided? || (decided_by_id.present? && !server_question_answered? && !server_question_declined?))
  end

  private
    def requests
      Array(mcp_state&.dig("requests"))
    end

    def asked_by_a_server?
      !asked_person? && !proposed_agent?
    end
end
