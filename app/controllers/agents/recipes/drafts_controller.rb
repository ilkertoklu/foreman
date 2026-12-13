class Agents::Recipes::DraftsController < ApplicationController
  include SetsUpRecipes

  before_action :set_recipe_setup

  def create
    redirect_to new_agents_recipe_agent_path(@recipe_setup.key, tools: tool_picks, project_id: params[:project_id], agent: recipe_answers)
  end
end
