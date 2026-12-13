class Agents::Recipes::SetupsController < ApplicationController
  include ProjectScoped, SetsUpRecipes

  project_optional
  before_action :set_recipe_setup

  def new
    @agent = @recipe_setup.agent(answers_kept_for(@recipe_setup)).tap { it.project = @project }
    @starts_by_itself = starts_by_itself?(@recipe_setup)
    @tries_by_itself = tries_by_itself?(@recipe_setup)
    forget_recipe_in_progress if @tries_by_itself
  end

  def create
    forget_recipe_in_progress
    @agent = @recipe_setup.agent(recipe_answers).tap { it.project = @project }

    if @recipe_setup.missing_tools.any?
      connect_missing_tool @recipe_setup, then_to: back_to_setup_url
    elsif @agent.save
      redirect_to @agent, notice: "#{@agent.name} is set up."
    else
      render :new, status: :unprocessable_content
    end
  end
end
