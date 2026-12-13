class Chats::ProjectsController < ApplicationController
  include ChatScoped

  def edit
  end

  def update
    if @chat.move_to(chosen_project)
      redirect_back_or_to @chat, notice: moved_notice
    else
      redirect_back_or_to @chat, alert: @chat.errors.full_messages.to_sentence
    end
  end

  private
    def chosen_project
      project_id = params.expect(chat: [ :project_id ])[:project_id]
      Current.user.visible_projects.find(project_id) if project_id.present?
    end

    def moved_notice
      if @chat.project
        "Moved the chat to #{@chat.project.name}. Your team can see it now."
      elsif @chat.agent
        "Took the chat out of the project. Now only you and the people who can see #{@chat.agent.name} can read it."
      else
        "Took the chat out of the project. Now only you can see it."
      end
    end
end
