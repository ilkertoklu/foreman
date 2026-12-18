class Agents::DraftsController < ApplicationController
  include ProjectScoped, BuildsAgents

  project_optional
  before_action :set_description

  rate_limit to: 10, within: 10.minutes, only: :create, by: -> { Current.user.id }, with: -> { refuse_too_many_drafts }

  def create
    @agent = Agent::Draft.new(Current.user, @description).to_agent
    @agent.project = @project if @project
    @choices = form_choices
  rescue Agent::Draft::Failed => error
    @error = error.message
  end

  private
    def set_description
      @description = params.dig(:draft, :description)
    end

    def refuse_too_many_drafts
      @error = "That’s a lot of drafts in a short time. Try again in a few minutes, or fill in the form yourself."
      render :create
    end
end
