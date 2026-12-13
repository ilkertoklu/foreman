class ProjectsController < ApplicationController
  include Autosave, Paginated, ProjectScoped

  skip_before_action :set_project, only: %i[ index new create ]
  before_action :ensure_manageable, only: %i[ edit update destroy ]

  def index
    @projects = Current.user.visible_projects.hq_first.alphabetically
    @agent_counts = Current.user.agent_counts_by_project
    @decision_counts = Current.user.pending_decision_counts_by_project
  end

  def show
    @chats = paginate @project.chats.includes(:creator, :guest_share).recent
    @agents = Current.user.accessible_agents.where(project: @project).includes(:pause, :last_run).alphabetically
    @waiting_agent_ids = Current.user.waiting_agent_ids
    @people = @project.people
    @instructions = @project.guidance_owner.instructions
    @templates_count = @project.guidance_owner.document_templates.count
  end

  def new
    @project = Current.account.projects.new(creator: Current.user, all_access: false)
  end

  def create
    @project = Current.account.projects.new(project_attributes)

    if @project.save
      @project.seat(chosen_people) if chosen_people
      redirect_to @project, notice: "#{@project.name} is created."
    else
      @chosen_people = chosen_people&.to_a
      render :new, status: :unprocessable_content
    end
  end

  def edit
  end

  def update
    updated = @project.update(project_attributes)
    @project.seat(chosen_people) if updated && chosen_people

    autosave updated do |saved|
      if saved
        redirect_to @project, notice: "Updated the project."
      else
        render :edit, status: :unprocessable_content
      end
    end
  end

  def destroy
    if @project.destroy
      redirect_to projects_path, notice: "Deleted #{@project.name}. Its chats are kept, and now only the people who started them can see them."
    else
      redirect_to @project, alert: @project.errors.full_messages.to_sentence
    end
  end

  private
    def set_project
      @project = Current.user.visible_projects.find(params[:id])
    end

    def project_params
      params.expect(project: [ :name, :description, :all_access, person_ids: [] ])
    end

    def project_attributes
      project_params.except(:person_ids)
    end

    def chosen_people
      Current.account.users.where(id: project_params[:person_ids]) if project_params.key?(:person_ids)
    end
end
