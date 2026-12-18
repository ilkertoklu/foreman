class JumpPanel
  VIEWS = { "all" => "All", "chats" => "Chats", "agents" => "Agents" }.freeze
  PINNED_LIMIT = 10
  RECENT_LIMIT = 30
  ROWS_PER_PROJECT = 5

  attr_reader :user, :view

  def initialize(user, view: nil, closed_projects: nil)
    @user = user
    @view = view.presence_in(VIEWS.keys) || VIEWS.keys.first
    @closed_project_ids = closed_projects.to_s.split(",")
  end

  def pinned_chats
    @pinned_chats ||= user.chats.pinned_conversations.includes(:project, :pin).limit(PINNED_LIMIT).load
  end

  def pinned_agents
    @pinned_agents ||= user.accessible_agents.joins(:pins).merge(user.agent_pins.order(created_at: :desc))
      .includes(:pause, :last_run, :project).limit(PINNED_LIMIT).load
  end

  def pinned?(agent)
    pinned_agents.include?(agent)
  end

  def projects
    @projects ||= user.visible_projects.hq_first.alphabetically.load
  end

  def open?(project)
    @closed_project_ids.exclude?(project.id.to_s)
  end

  def latest_chats_in(project)
    (@latest_chats_by_project ||= latest_chats_by_project).fetch(project.id, [])
  end

  def more_chats_in(project)
    (@chat_counts_by_project ||= project_chats.where(project: projects).group(:project_id).count).fetch(project.id, 0) - latest_chats_in(project).size
  end

  def agents_in(project)
    agents.select { it.project_id == project.id }
  end

  def decisions_waiting_in(project)
    (@decisions_waiting_by_project ||= user.pending_decision_counts_by_project).fetch(project.id, 0)
  end

  def chats_shown_to_guest
    @chats_shown_to_guest ||= Chat.shown_to_guest(user).recent.limit(RECENT_LIMIT).load
  end

  def recent_chats
    @recent_chats ||= begin
      chats = user.chats.unpinned_conversations
      chats = chats.where(project: nil) if view == "all"
      chats.includes(:project, :pin).limit(RECENT_LIMIT).load
    end
  end

  def agents
    @agents ||= user.accessible_agents.where.not(id: pinned_agents.map(&:id)).includes(:pause, :last_run, :project).sort_by { [ waiting_on_you?(it) ? 0 : 1, -last_ran_at(it).to_i, it.name ] }
  end

  def navigation_names_version
    user.navigation_names_version(projects: projects, agents: (view == "chats" ? user.accessible_agents : [ *pinned_agents, *agents ]))
  end

  def waiting_on_you?(agent)
    (@waiting_agent_ids ||= user.waiting_agent_ids).include?(agent.id)
  end

  def manages?(agent)
    @managed_agent_ids ||= Agent.managed_by(user).ids.to_set
    @managed_agent_ids.include?(agent.id)
  end

  private
    def last_ran_at(agent)
      agent.last_run&.created_at
    end

    def project_chats
      Chat.conversations.unarchived.where.not(id: pinned_chats.map(&:id))
    end

    def latest_chats_by_project
      ranked = project_chats.where(project: projects).select("chats.*, ROW_NUMBER() OVER (PARTITION BY chats.project_id ORDER BY chats.updated_at DESC) AS place_in_project")
      Chat.from(ranked, :chats).where(place_in_project: ..ROWS_PER_PROJECT).recent.eager_load(:pin).group_by(&:project_id)
    end
end
