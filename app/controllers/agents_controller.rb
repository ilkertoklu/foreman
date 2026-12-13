class AgentsController < ApplicationController
  include Paginated, ProjectScoped, BuildsAgents, AgentPage

  before_action :set_agent, only: %i[ edit update ]
  project_optional only: :new

  AGENT_LISTS = %w[ mine all ].freeze
  DEFAULT_AGENT_LIST = "all"

  def index
    @list = params[:list].presence_in(AGENT_LISTS) || DEFAULT_AGENT_LIST
    @query = params[:q].to_s.squish.first(100)
    @projects = Current.user.visible_projects.hq_first.alphabetically
    @waiting_agent_ids = Current.user.waiting_agent_ids
    @agents = agents_in_list.matching(@query).includes(:pause, :creator, :last_run, :project).alphabetically
  end

  def show
    @agent = Agent.visible_to(Current.user).find(params[:id])
    @filter = params[:filter].presence_in(Agent::RUN_FILTERS)
    @runs = paginate @agent.runs_shown(@filter, to: Current.user) if @agent.runs_visible_to?(Current.user)
    prepare_agent_page
  end

  def new
    @agent = Current.user.agents.new(project: @project)
    @choices = form_choices
  end

  def create
    @agent = Current.user.agents.new(agent_params)

    if create_agent
      redirect_to @agent, notice: "#{@agent.name} is set up."
    else
      @choices = form_choices
      render :new, status: :unprocessable_content
    end
  end

  def edit
    @choices = form_choices
  end

  def update
    if @agent.update(agent_params)
      redirect_to @agent, notice: "Saved your changes."
    else
      @choices = form_choices
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    @agent = Agent.managed_by(Current.user).find(params[:id])
    @agent.destroy
    redirect_to agents_path, notice: "Deleted #{@agent.name}."
  end

  private
    def agents_in_list
      @list == "mine" ? Current.user.agents : Current.user.accessible_agents
    end

    def set_agent
      @agent = Current.user.agents.find(params[:id])
    end
end
