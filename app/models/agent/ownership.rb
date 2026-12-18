module Agent::Ownership
  extend ActiveSupport::Concern

  included do
    has_many :approverships, class_name: "Agent::Approver", dependent: :delete_all
    has_many :approvers, -> { alphabetically }, through: :approverships, source: :user

    scope :shared_with, ->(user) { where(project_id: user.visible_projects.select(:id)) }
    scope :accessible_to, ->(user) { where(creator: user).or(shared_with(user)) }
    scope :managed_by, ->(user) { user.owner? ? where(account: user.account) : where(creator: user) }
    scope :with_approver, ->(user) {
      where(id: Agent::Approver.where(user: user).select(:agent_id), account_id: user.account_id).merge(in_projects_visible_to(user))
    }
    scope :in_projects_visible_to, ->(user) { where(project_id: nil).or(where(project_id: user.visible_projects.select(:id))) }
    scope :visible_to, ->(user) { accessible_to(user).or(managed_by(user)).or(with_approver(user)) }
    scope :with_decider, ->(user) {
      left_to_the_creator = where(creator: user).where.not(id: Agent::Approver.eligible.select(:agent_id))
      user.deactivated? || user.guest? ? left_to_the_creator : with_approver(user).or(left_to_the_creator)
    }

    after_create { approverships.create(user: creator) }
    after_update_commit :reconnect_former_readers, if: -> { saved_change_to_project_id? && project_id_before_last_save }
  end

  def accessible_to?(user)
    self.class.accessible_to(user).exists?(id)
  end

  def managed_by?(user)
    creator == user || (user.owner? && user.account_id == account_id)
  end

  def shows_connections_to?(user)
    managed_by?(user) || approver?(user)
  end

  def runs_visible_to?(user)
    creator == user || (project ? eligible_approver?(user) : approver?(user))
  end

  def run_followers
    readers = project ? eligible_approvers : eligible_approvers.where(id: approverships.select(:user_id))
    account.users.active.where(id: creator_id).or(account.users.active.where(id: readers.select(:id)))
  end

  def eligible_approver?(user)
    eligible_approvers.exists?(user.id)
  end

  def possible_approvers
    eligible_approvers.alphabetically
  end

  def deciders
    approving = approvers.merge(eligible_approvers)
    approving.exists? ? approving : User.where(id: creator_id)
  end

  def update_approvers(users)
    users = possible_approvers.where(id: users).to_a
    return false if users.empty?

    before = approvers.to_a
    transaction do
      approverships.where.not(user: users).delete_all
      approverships.insert_all users.map { { user_id: it.id } }, unique_by: %i[ agent_id user_id ]
    end
    approvers.reset
    removed = before - users
    (removed | (users - before)).each { Decision.broadcast_to(it) }
    removed.each(&:reconnect_streams) unless project
    true
  end

  def remove_approver(approver)
    approverships.where(user: approver).delete_all
    approverships.create_or_find_by(user: creator) if approverships.none? && creator != approver
  end

  def hand_to(successor)
    keys = usable_connections.standard.distinct.pluck(:integration_key)
    replacements = successor.available_connections.where(integration_key: keys)
    previous = creator

    transaction do
      update_columns creator_id: successor.id, watch_connection_id: watched_connection_for(successor)&.id
      self.connections = replacements
      approverships.where(user: previous).delete_all
      approverships.find_or_create_by(user: successor)
    end
    approvers.reset

    integrations_left_behind = keys - replacements.pluck(:integration_key)
    integrations_left_behind.map { Integration.find(it).name }
  end

  private
    def people_with_access
      people = account.users.active.not_guest
      project ? people.where(id: creator_id).or(people.where(id: project.viewers.select(:id))) : people.where(id: creator_id)
    end

    def eligible_approvers
      project ? account.members.merge(project.viewers) : account.members
    end

    def approver?(user)
      eligible_approver?(user) && approverships.exists?(user: user)
    end

    def watched_connection_for(successor)
      successor.connection_to(watch_connection.integration_key) if watch_connection
    end

    def reconnect_former_readers
      account.users.active.where.not(id: creator_id).reconnect_streams
    end
end
