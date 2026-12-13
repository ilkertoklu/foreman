class Agents::Recipes::AgentsController < ApplicationController
  include ProjectScoped, SetsUpRecipes, BuildsAgents

  project_optional only: :new
  before_action :set_recipe_setup

  def new
    @agent = @recipe_setup.agent(recipe_answers).tap { it.project = @project }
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
end
