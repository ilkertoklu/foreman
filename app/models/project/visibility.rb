module Project::Visibility
  extend ActiveSupport::Concern

  VISIBLE_TO_THE_JOINED_USER = <<~SQL.squish
    projects.account_id = users.account_id AND (
      (users.role = 'guest' AND EXISTS (SELECT 1 FROM project_guests WHERE project_guests.project_id = projects.id AND project_guests.user_id = users.id))
      OR users.role = 'owner'
      OR (users.role = 'member' AND (projects.all_access OR projects.creator_id = users.id
        OR EXISTS (SELECT 1 FROM project_accesses WHERE project_accesses.project_id = projects.id AND project_accesses.user_id = users.id))))
  SQL

  included do
    has_many :accesses, dependent: :delete_all
    has_many :members, -> { active.alphabetically }, through: :accesses, source: :user
    has_and_belongs_to_many :guests, -> { active.alphabetically }, class_name: "User", join_table: :project_guests

    before_destroy -> { Chat::GuestShare.where(chat: chats).delete_all }
    after_update_commit :disconnect_the_uninvited, if: -> { saved_change_to_all_access?(to: false) }

    scope :visible_to, ->(user) { where(account_id: user.account_id).where(User.where(id: user).where(VISIBLE_TO_THE_JOINED_USER).arel.exists) }
    scope :visible_to_the_joined_user, -> { where(VISIBLE_TO_THE_JOINED_USER) }
  end

  def invite_only?
    !all_access?
  end

  def admits_guests?
    !hq?
  end

  def viewers
    account.users.seeing(Project.where(id: id))
  end

  def invite(user)
    accesses.find_or_create_by!(user: user) if user.account_id == account_id && !user.guest?
  end

  def let_in(guest)
    guests << guest if admits_guests? && guest.guest? && guest.account_id == account_id && !guests.include?(guest)
  end

  private
    def disconnect_the_uninvited
      account.users.active.where.not(id: [ creator_id, *members.ids ].compact).each(&:reconnect_streams)
    end
end
