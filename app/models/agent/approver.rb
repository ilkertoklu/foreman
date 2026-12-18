class Agent::Approver < ApplicationRecord
  belongs_to :agent
  belongs_to :user

  validate :user_can_approve_for_agent

  scope :eligible, -> {
    people = joins(:agent, :user).merge(User.active.not_guest).where("users.account_id = agents.account_id")
    people.where(agents: { project_id: nil }).or(people.merge(User.seeing(Project.where("projects.id = agents.project_id"))))
  }

  private
    def user_can_approve_for_agent
      errors.add :user, "can’t be an approver for this agent" unless agent && user && agent.eligible_approver?(user)
    end
end
