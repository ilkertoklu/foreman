class Agents::ProjectsController < ApplicationController
  include AgentScoped

  def edit
  end

  def update
    if @agent.update(project: chosen_project)
      redirect_back_or_to @agent, notice: moved_notice
    else
      redirect_back_or_to @agent, alert: @agent.errors.full_messages.to_sentence
    end
  end

  private
    def chosen_project
      project_id = params.expect(agent: [ :project_id ])[:project_id]
      Current.user.visible_projects.find(project_id) if project_id.present?
    end

    def moved_notice
      if @agent.project
        "#{@agent.name} moved to #{@agent.project.name}. Everyone in the project can talk to it."
      else
        "#{@agent.name} is no longer in a project."
      end
    end
end
