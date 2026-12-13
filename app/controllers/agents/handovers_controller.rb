class Agents::HandoversController < ApplicationController
  include AgentScoped

  also_managed_by_account_owners
  require_owner

  def create
    successor = @agent.creator.teammates.find(params.expect(handover: :user_id)[:user_id])
    missing = @agent.hand_to(successor)

    redirect_to @agent, notice: "#{@agent.name} now works on #{successor.name}’s behalf." +
      (missing.any? ? " #{successor.name} hasn’t connected #{missing.to_sentence}, so the agent will work without them." : "")
  end
end
