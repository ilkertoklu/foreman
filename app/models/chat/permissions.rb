module Chat::Permissions
  extend ActiveSupport::Concern

  SENSITIVE_WORDS = %w[
    delete deletes deleting remove removes removing destroy destroys erase purge trash discard
    share shares shared sharing unshare invite invites invitation uninvite
    permission permissions access grant grants revoke revokes
    collaborator collaborators member members membership memberships role roles visibility ownership
  ].to_set.freeze

  PERMISSION_MODES = {
    "ask" => Choice.new("Ask first", "You approve every change."),
    "edits" => Choice.new("Allow edits", "Deleting, sharing and changing access still ask.", "Edits allowed"),
    "everything" => Choice.new("Allow everything", "Deleting and sharing don’t ask either. Only sending email and setting up agents ask.", "Everything allowed")
  }.freeze
  DEFAULT_PERMISSION_MODE = "edits"

  included do
    enum :permission_mode, PERMISSION_MODES.keys.index_by(&:itself), prefix: :permits

    scope :with_borrowed_agent, -> {
      creator_sees_its_project = User.where("users.id = chats.creator_id").seeing(Project.where("projects.id = agents.project_id"))
      where(trigger: nil).where(Agent.where("agents.id = chats.agent_id AND agents.creator_id <> chats.creator_id").where(creator_sees_its_project.arel.exists).arel.exists)
    }
    scope :with_agent_deciders, -> { runs.where.not(agent_id: nil).or(with_borrowed_agent) }
  end

  class_methods do
    def permission_modes_in(account)
      account.allow_everything_enabled? ? PERMISSION_MODES.keys : PERMISSION_MODES.keys - [ "everything" ]
    end
  end

  def permission_mode
    permits_everything? && !allows_everything? ? "edits" : super
  end

  def asks_before_every_change?
    borrowed_agent? || outside_input? || borrowed_project? || forked?
  end

  def borrowed_agent?
    acting_agent.present? && acting_agent.creator != creator
  end

  def allowable_in_chat?(tool_call, by: creator)
    loosenable?(tool_call, by: by) && known_not_sensitive?(tool_call)
  end

  def asks_every_time?(tool_call, by: creator)
    loosenable?(tool_call, by: by) && !known_not_sensitive?(tool_call)
  end

  def asks_approval_for?(source, tool)
    return false if tool.read_only? || rehearsal?
    return true if asks_before_every_change? || source.always_asks?(tool.name)
    return !allows_everything? if sensitive_change?(tool)

    !(allows_edits? || allowed_tool_names.include?(tool.name))
  end

  def record_unasked_change(tool_call)
    tool, source = to_llm.tools[tool_call.name.to_sym], tool_source(tool_call.name)
    return if tool.nil? || source.nil? || tool.read_only? || asks_approval_for?(source, tool)

    if (unasked = tool_calls.find_by(tool_call_id: tool_call.id, approval: nil))
      Chat::UnaskedChange.find_or_create_by!(tool_call: unasked)
    end
  end

  def reason_for_asking_about(tool_call)
    source = tool_source(tool_call.name)

    if tool_call.name == Chat::ProposeAgentTool.tool_name then :lasting_change
    elsif outside_input? then :outside_input
    elsif borrowed_project? then :borrowed_project
    elsif forked? then :forked
    elsif borrowed_agent? then :borrowed_agent
    elsif source&.always_asks?(tool_call.name) then :irrevocable
    elsif run? then :agent_run
    elsif !known_not_sensitive?(tool_call) || allows_edits? then :sensitive
    else :ask_first
    end
  end

  def loosened_tool_names
    allowed_before_sensitive_ones_asked = tool_calls.where(name: allowed_tool_names, id: Decision::Request.where(sensitive: true).select(:tool_call_id)).distinct.pluck(:name)
    allowed_tool_names.reject { allowed_before_sensitive_ones_asked.include?(it) || sensitive_name?(it) }
  end

  def allows_edits?
    !permits_ask?
  end

  def allows_everything?
    permits_everything? && account.allow_everything_enabled?
  end

  def offers_changes?
    !account.changes_disabled?
  end

  def relaxable?
    !asks_before_every_change? && !rehearsal? && offers_changes?
  end

  private
    def borrowed_project?
      working_project&.instructions_from_others?(creator)
    end

    def record_decision_requests(tools)
      undecided_tool_calls.where.not(id: Decision::Request.select(:tool_call_id)).each do |tool_call|
        Decision::Request.create!(tool_call: tool_call, sensitive: sensitive_change?(tools[tool_call.name.to_sym]))
      end
    end

    def sensitive_change?(tool)
      tool.nil? || declared_destructive?(tool) || sensitive_name?(tool.try(:server_name) || tool.name)
    end

    def declared_destructive?(tool)
      if tool.is_a?(RubyLLM::MCP::Tool)
        tool.instance_variable_get(:@annotations).to_h["destructiveHint"] == true
      else
        tool.try(:destructive?) == true
      end
    end

    def sensitive_name?(name)
      name.to_s.underscore.split(/[^a-z]+/).any? { SENSITIVE_WORDS.include?(it) }
    end

    def known_not_sensitive?(tool_call)
      Decision::Request.exists?(tool_call: tool_call, sensitive: false)
    end

    def loosenable?(tool_call, by:)
      source = tool_source(tool_call.name)
      by == creator && source.present? && !asks_before_every_change? && !source.always_asks?(tool_call.name)
    end
end
