class Agents::TeamsAnswersController < ApplicationController
  include AgentScoped

  also_managed_by_account_owners
  require_owner

  def create
    if @agent.answer_in_teams
      redirect_to @agent, notice: "#{@agent.name} now answers in #{@agent.teams_place.title} channels."
    else
      redirect_to @agent, alert: @agent.errors.full_messages.to_sentence
    end
  end

  def destroy
    @agent.stop_answering_in_teams
    redirect_to @agent, notice: "#{@agent.name} no longer answers in Teams."
  end
end
