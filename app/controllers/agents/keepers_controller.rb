class Agents::KeepersController < ApplicationController
  include AgentScoped

  def update
    if @agent.keep_by(Current.account.users.active.where(id: params.expect(keepers: [ user_ids: [] ])[:user_ids]).to_a)
      redirect_to @agent, notice: "Updated the approvers for #{@agent.name}."
    else
      redirect_to @agent, alert: "Choose at least one approver."
    end
  end
end
