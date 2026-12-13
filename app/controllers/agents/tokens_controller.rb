class Agents::TokensController < ApplicationController
  include AgentScoped

  def update
    @agent.regenerate_token
    redirect_to @agent, notice: "Renewed the addresses. The old ones no longer work."
  end
end
