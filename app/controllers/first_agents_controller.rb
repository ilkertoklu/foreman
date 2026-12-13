class FirstAgentsController < ApplicationController
  include SetsUpRecipes, AnswerRateLimited

  before_action :set_first_agent
  before_action :require_recipe, only: :create

  def show
    if @first_agent.recipe
      @agent = @first_agent.agent(answers_kept_for(@first_agent.setup))
      @starts_by_itself = starts_by_itself?(@first_agent.setup)
    end
  end

  def create
    @agent = @first_agent.agent(recipe_answers)

    if @first_agent.missing_tools.any?
      connect_missing_tool @first_agent.setup, then_to: first_agent_url(role: @first_agent.role, recipe: @first_agent.recipe_key)
    elsif @agent.save
      start @agent
    else
      render :show, status: :unprocessable_content
    end
  end

  def destroy
    forget_recipe_in_progress
    Current.user.skip_first_agent
    redirect_to new_chat_path
  end

  private
    def set_first_agent
      @first_agent = FirstAgent.new(Current.user, role: params[:role], recipe: params[:recipe])
    end

    def require_recipe
      redirect_to first_agent_path(role: @first_agent.role) unless @first_agent.recipe
    end

    def start(agent)
      forget_recipe_in_progress

      if run = agent.run_later
        redirect_to chat_path(run)
      else
        redirect_to agent, alert: ChatModel::NONE_AVAILABLE
      end
    end
end
