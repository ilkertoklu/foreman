class Agents::PausesController < ApplicationController
  include AgentScoped

  also_managed_by_account_owners

  def create
    @agent.pause_by(Current.user)
    redirect_to @agent, notice: "#{@agent.name} is paused. It won’t run on its own until you resume it."
  end

  def destroy
    if !@agent.resumable?
      redirect_to @agent, alert: "#{@agent.creator.name} has left the account. Hand #{@agent.name} over to a new owner before resuming it."
    elsif @agent.resume
      redirect_to @agent, notice: "#{@agent.name} is running again."
    else
      redirect_to @agent, alert: "#{@agent.name} can’t run again until you fix this: #{@agent.errors.full_messages.to_sentence}."
    end
  end
end
