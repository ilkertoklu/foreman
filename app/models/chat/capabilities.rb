module Chat::Capabilities
  extend ActiveSupport::Concern

  def acting_agent
    @acting_agent = (agent if agent && (run? || agent.accessible_to?(creator))) || agent_on_trial unless defined?(@acting_agent)
    @acting_agent
  end

  def trial?
    trial.present?
  end

  def runs_an_agent?
    run? || trial?
  end

  def connections
    @connections ||= (acting_agent&.usable_connections || creator.available_connections).to_a
  end

  def working_project
    project || acting_agent&.project
  end

  def outside_input?
    triggered_by_webhook? || triggered_by_email? || triggered_by_outlook? || triggered_by_teams? || triggered_by_teams_mention? || triggered_by_watch?
  end

  def outside_input_origin
    case trigger
    when "webhook" then "A webhook request from outside started this run."
    when "teams" then "A Teams post from outside started this run."
    when "teams_mention" then "Someone mentioning the agent in Teams started this run."
    when "watch" then "A new item in the watched tool started this run."
    else "An email from outside started this run."
    end
  end

  def searches_web?
    account.web_search_enabled? && chat_model&.web_search? && (web_search? || web_search_switch_unavailable?)
  end

  def runs_code?
    account.code_execution_enabled? && RubyLLM.sandbox&.supported?
  end

  def code_file_names
    code_files.pluck(:filename).uniq
  end

  def code_files_include_pdfs?
    code_files.exists?(content_type: "application/pdf")
  end

  def converts_office_templates?
    document_templates.any?(&:in_template_format?)
  end

  def remembers?
    !runs_an_agent?
  end

  def remembered_facts
    creator.memories.chronologically.pluck(:content)
  end

  private
    def code_files
      ActiveStorage::Blob.joins(:attachments).merge(ActiveStorage::Attachment.where(record_type: Message.name, record_id: messages.questions.select(:id)))
    end

    def agent_on_trial
      Agent.new(account: account, creator: creator, **trial.symbolize_keys) if trial?
    end

    def web_search_switch_unavailable?
      teams_conversation.present? || whatsapp_conversation.present?
    end
end
