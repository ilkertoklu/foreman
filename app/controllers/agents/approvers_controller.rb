class Agents::ApproversController < ApplicationController
  include AgentScoped

  def update
    if @agent.update_approvers(Current.account.users.active.where(id: params.expect(approvers: [ user_ids: [] ])[:user_ids]).to_a)
      redirect_to @agent, notice: "Updated the approvers for #{@agent.name}."
    else
      redirect_to @agent, alert: "Choose at least one approver."
    end
  end
end
