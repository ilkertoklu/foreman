class Agents::PinsController < ApplicationController
  include AgentScoped

  allow_readers

  def create
    @agent.pin_by(Current.user)
    redirect_back_or_to @agent, notice: "Pinned #{@agent.name}."
  end

  def destroy
    @agent.unpin_by(Current.user)
    redirect_back_or_to @agent, notice: "Unpinned."
  end
end
