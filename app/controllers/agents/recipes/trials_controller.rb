class Agents::Recipes::TrialsController < ApplicationController
  include ProjectScoped, SetsUpRecipes, AnswerRateLimited

  project_optional
  before_action :set_recipe_setup

  def create
    @agent = @recipe_setup.agent(recipe_answers).tap { it.project = @project }

    if @recipe_setup.missing_tools.any?
      connect_missing_tool @recipe_setup, trying: true, then_to: back_to_setup_url
    elsif (trial = @agent.try_out)
      redirect_to trial
    else
      redirect_back_or_to back_to_setup_url, alert: @agent.errors.full_messages.first || ChatModel::NONE_AVAILABLE
    end
  end
end
