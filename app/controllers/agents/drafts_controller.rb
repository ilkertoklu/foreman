class Agents::DraftsController < ApplicationController
  include ProjectScoped, BuildsAgents

  project_optional

  rate_limit to: 10, within: 10.minutes, only: :create, by: -> { Current.user.id }

  def create
    @description = params.dig(:draft, :description)
    @agent = Agent::Draft.new(Current.user, @description).to_agent
    @agent.project = @project if @project
    @choices = form_choices
  rescue Agent::Draft::Failed => error
    @error = error.message
  end
end
