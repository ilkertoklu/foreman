module Chat::Responding
  extend ActiveSupport::Concern

  PROVIDER_QUOTA_EXHAUSTED = ->(error) { error.is_a?(RubyLLM::Error) && error.error_code.to_s.in?(%w[ insufficient_quota project_spend_limit_exceeded billing_not_active ]) }

  FAILURE_MESSAGES = {
    RubyLLM::UnsupportedAttachmentError => "This model can’t read one of the attached file types. Try another model, or attach the file as a PDF.",
    RubyLLM::UnauthorizedError => "This model isn’t available right now. Start a new chat with another model, and if the problem continues, write to #{Rails.application.config.x.support_email}.",
    RubyLLM::PaymentRequiredError => "This model isn’t available right now. Start a new chat with another model, and if the problem continues, write to #{Rails.application.config.x.support_email}.",
    PROVIDER_QUOTA_EXHAUSTED => "This model isn’t available right now. Start a new chat with another model, and if the problem continues, write to #{Rails.application.config.x.support_email}.",
    RubyLLM::RateLimitError => "The model provider is too busy right now. Try again in a little while.",
    RubyLLM::OverloadedError => "The model provider is too busy right now. Try again in a little while.",
    ConnectionServer::Refused => ->(error) { "#{error.message}. Check it on the Connections page, and reconnect it if needed." },
    RubyLLM::MCP::Error => "Couldn’t reach one of your connected tools. Check it on the Connections page.",
    Account::Credits::Exhausted => "The account is out of credits. To go on, the account owner needs to add credits on the Billing page.",
    Account::Credits::FreeLimitReached => "The free model’s limit of #{Plan::FREE_REQUESTS_PER_DAY} requests a day is used up. Continue tomorrow, or start a new chat with another model.",
    Account::Credits::BudgetExceeded => "You’ve reached your monthly credit limit. The account owner can raise the monthly limit per person on the Billing page. Free models don’t count toward it."
  }

  RUN_FAILURE_MESSAGES = {
    RubyLLM::UnauthorizedError => "This model isn’t available right now. Choose another model in the agent’s settings, and if the problem continues, write to #{Rails.application.config.x.support_email}.",
    RubyLLM::PaymentRequiredError => "This model isn’t available right now. Choose another model in the agent’s settings, and if the problem continues, write to #{Rails.application.config.x.support_email}.",
    PROVIDER_QUOTA_EXHAUSTED => "This model isn’t available right now. Choose another model in the agent’s settings, and if the problem continues, write to #{Rails.application.config.x.support_email}.",
    Account::Credits::FreeLimitReached => "The free model’s limit of #{Plan::FREE_REQUESTS_PER_DAY} requests a day is used up. Try again tomorrow, or choose another model in the agent’s settings."
  }

  STREAM_INTERVAL = 0.1.seconds
  STALLED_AFTER = 5.minutes
  RUN_STATUSES = { "idle" => "Done", "responding" => "Running", "waiting_for_approval" => "Waiting for approval", "failed" => "Failed" }.freeze

  included do
    enum :status, RUN_STATUSES.keys.index_by(&:itself), default: :idle

    scope :stalled, -> { responding.where(claim_token: nil, updated_at: ...STALLED_AFTER.ago) }
  end

  def respond_later
    show_status "responding"
    Chat::ResponseJob.perform_later(self)
  rescue
    update_columns reply_error: "Couldn’t send the message. Try again."
    show_status "failed"
    raise
  end

  def respond
    return if orphaned_run?

    configured = ChatAgent.find(id)
  rescue => error
    fail_with error
    broadcast_status if settle_status
    raise
  else
    configured.reply
  end

  def reply
    show_status "responding" unless complete?
    @answering_from = messages.questions.maximum(:id)
    complete { |chunk| stream chunk }
  rescue RubyLLM::CancelledError
    @moved_on = true
  rescue Account::Credits::Exhausted => error
    fail_with error
    account.notify_credits_exhausted
  rescue ConnectionServer::Refused => error
    fail_with error
    error.connection.broke error.message
  rescue *Upstream::FAILURES => error
    fail_with error
  rescue => error
    fail_with error
    raise
  ensure
    account.charge_usage
    settled = settle_status
    continue_with_connected_services if waiting_for_approval?
    @moved_on ? answered : (broadcast_status if settled)
  end

  def message_added(message)
    @moved_on = true
    broadcast_queue if message.role == :user

    if message.tool_result?
      keep_code_files(tool_calls.find_by(tool_call_id: message.tool_call_id))
      broadcast_turn
    end
  end

  def report
    messages.answers.with_content.last&.content
  end

  def answers_since(question_id)
    answers = messages.answers.with_content.where(id: question_id.to_i..).order(:id).to_a
    final_answers = answers.reject(&:tool_call?).presence || answers.last(1)
    final_answers.map(&:content).join("\n\n")
  end

  def chat_model
    ChatModel.for(model&.model_id, model&.provider)
  end

  private
    def record_sources
      rows = messages.where(id: @answering_from.to_i..).order(:id).pluck(:id, :role)
      turn_ends = rows.each_cons(2).filter_map { |(id, role), (_, next_role)| id if role == "assistant" && next_role == "user" }
      turn_ends << rows.last.first if rows.last&.last == "assistant"
      messages.where(id: turn_ends).each(&:record_sources)
    end

    def orphaned_run?
      run? && agent_id.nil?
    end

    def show_status(status)
      unless self.status == status
        update_columns status: status, updated_at: Time.current
        broadcast_status
      end
    end

    def settle_status
      waiting = pending_questions.any?
      record_decision_requests(to_llm.tools) if waiting
      status = waiting ? "waiting_for_approval" : (reply_error.present? ? "failed" : "idle")

      if self.status != status && self.class.where(id: id, claim_token: nil).update_all(status: status, updated_at: Time.current) == 1
        self.status = status
        clear_attribute_changes [ :status ]
      end
    end

    def fail_with(error)
      @moved_on = true
      Rails.logger.warn "Chat #{id} failed: #{error.class}#{" (#{error.error_code})" if error.try(:error_code)}: #{error.message}"
      message = ((RUN_FAILURE_MESSAGES if run?).to_h.find { |kind, _| kind === error } || FAILURE_MESSAGES.find { |kind, _| kind === error })&.last
      message = message.call(error) if message.respond_to?(:call)
      update_columns reply_error: message || reply_error.presence || I18n.t("ruby_llm.reply_error.failed")
    end

    def answered
      record_sources
      broadcast_status
      broadcast_messages
      Chat::TitleJob.perform_later(self) if idle? && !run? && messages.questions.one?
      report_run if run?
      PushNotification.answer_ended(self)
      (teams_conversation || teams_thread)&.reply_later(from: @answering_from)
      whatsapp_conversation&.reply_later(from: @answering_from)
    end

    def stream(chunk)
      if adds_text?(chunk)
        broadcast_chunk chunk
        @streamed = [ chunk.message, +chunk.message.content.to_s ] unless @streamed&.first == chunk.message
        @streamed.last << chunk.content
        @streamed_unsent = true
      end

      if @streamed_unsent && !@streamed_sent_at&.after?(STREAM_INTERVAL.ago)
        broadcast_disclosed_text(*@streamed)
        @streamed_unsent, @streamed_sent_at = false, Time.current
      end

      (teams_conversation || teams_thread)&.keep_typing
    end

    def adds_text?(chunk)
      !chunk.content.to_s.empty?
    end

    def report_run
      return unless messages.questions.one?

      if waiting_for_approval?
        deciders.each { AgentMailer.approval_needed(self, it).deliver_later } unless agent_keeps_quiet?
      elsif (idle? && !stopped?) || failed?
        agent&.deliver_later(self) unless rehearsal? || triggered_by_teams_mention?
      end
    end
end
