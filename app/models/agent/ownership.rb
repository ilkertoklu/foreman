module Agent::Ownership
  extend ActiveSupport::Concern

  included do
    has_many :keeperships, class_name: "Agent::Keeper", dependent: :delete_all
    has_many :keepers, -> { alphabetically }, through: :keeperships, source: :user

    scope :shared_with, ->(user) { where(project_id: user.visible_projects.select(:id)) }
    scope :accessible_to, ->(user) { where(creator: user).or(shared_with(user)) }
    scope :managed_by, ->(user) { user.owner? ? where(account: user.account) : where(creator: user) }
    scope :kept_by, ->(user) {
      where(id: Agent::Keeper.where(user: user).select(:agent_id), account_id: user.account_id).merge(in_projects_visible_to(user))
    }
    scope :in_projects_visible_to, ->(user) { where(project_id: nil).or(where(project_id: user.visible_projects.select(:id))) }
    scope :visible_to, ->(user) { accessible_to(user).or(managed_by(user)).or(kept_by(user)) }
    scope :with_decider, ->(user) {
      left_to_the_creator = where(creator: user).where.not(id: Agent::Keeper.keepable.select(:agent_id))
      user.deactivated? || user.guest? ? left_to_the_creator : kept_by(user).or(left_to_the_creator)
    }

    after_create { keeperships.create(user: creator) }
    after_update_commit :reconnect_former_readers, if: -> { saved_change_to_project_id? && project_id_before_last_save }
  end

  def accessible_to?(user)
    self.class.accessible_to(user).exists?(id)
  end

  def managed_by?(user)
    creator == user || (user.owner? && user.account_id == account_id)
  end

  def shows_connections_to?(user)
    managed_by?(user) || kept_by?(user)
  end

  def runs_visible_to?(user)
    creator == user || (project ? keepable_by?(user) : kept_by?(user))
  end

  def run_followers
    readers = project ? keepable_people : keepable_people.where(id: keeperships.select(:user_id))
    account.users.active.where(id: creator_id).or(account.users.active.where(id: readers.select(:id)))
  end

  def keepable_by?(user)
    keepable_people.exists?(user.id)
  end

  def possible_keepers
    keepable_people.alphabetically
  end

  def deciders
    keeping = keepers.merge(keepable_people)
    keeping.exists? ? keeping : User.where(id: creator_id)
  end

  def keep_by(users)
    users = possible_keepers.where(id: users).to_a
    return false if users.empty?

    before = keepers.to_a
    transaction do
      keeperships.where.not(user: users).delete_all
      users.each { keeperships.find_or_create_by!(user: it) }
    end
    keepers.reset
    ((before - users) | (users - before)).each { Decision.broadcast_to(it) }
    true
  end

  def release(keeper)
    keeperships.where(user: keeper).delete_all
    keeperships.create(user: creator) if keeperships.none? && creator != keeper
  end

  def hand_to(successor)
    keys = usable_connections.standard.distinct.pluck(:integration_key)
    replacements = successor.available_connections.where(integration_key: keys)
    previous = creator

    transaction do
      update_columns creator_id: successor.id, watch_connection_id: watched_connection_for(successor)&.id
      self.connections = replacements
      keeperships.where(user: previous).delete_all
      keeperships.find_or_create_by(user: successor)
    end
    keepers.reset

    integrations_left_behind = keys - replacements.pluck(:integration_key)
    integrations_left_behind.map { Integration.find(it).name }
  end

  private
    def people_with_access
      people = account.users.active.not_guest
      project ? people.where(id: creator_id).or(people.where(id: project.viewers.select(:id))) : people.where(id: creator_id)
    end

    def keepable_people
      project ? account.members.merge(project.viewers) : account.members
    end

    def kept_by?(user)
      keepable_by?(user) && keeperships.exists?(user: user)
    end

    def watched_connection_for(successor)
      successor.connection_to(watch_connection.integration_key) if watch_connection
    end

    def reconnect_former_readers
      account.users.active.where.not(id: creator_id).reconnect_streams
    end
end
