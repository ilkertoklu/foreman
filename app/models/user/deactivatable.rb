module User::Deactivatable
  extend ActiveSupport::Concern

  included do
    scope :active, -> { where(deactivated_at: nil) }
  end

  def removable_by?(viewer)
    !owner? && (viewer == self || manageable_by?(viewer))
  end

  def deactivated?
    deactivated_at.present?
  end

  def deactivate(by: self)
    transaction do
      chats.responding.find_each(&:cancel)
      agents.each { it.pause_by(by) }
      Agent.where(id: approverships.select(:agent_id)).find_each { it.remove_approver(self) }
      connections.destroy_all
      push_subscriptions.delete_all
      phone&.destroy
      project_accesses.delete_all
      guest_projects.clear
      update!(deactivated_at: Time.current)
      account.regenerate_join_code if removed_member?(by)
    end
    reconnect_streams
  end

  private
    def removed_member?(by)
      by != self && !guest?
    end
end
