module Project::Visibility
  extend ActiveSupport::Concern

  included do
    has_many :accesses, dependent: :delete_all
    has_many :members, -> { active.alphabetically }, through: :accesses, source: :user
    has_and_belongs_to_many :guests, -> { active.alphabetically }, class_name: "User", join_table: :project_guests

    before_destroy -> { Chat::GuestShare.where(chat: chats).delete_all }
    after_update_commit :disconnect_the_uninvited, if: -> { saved_change_to_all_access?(to: false) }

    scope :visible_to, ->(user) {
      if user.guest?
        where(id: user.guest_project_ids)
      elsif user.owner?
        where(account: user.account)
      else
        where(account: user.account, all_access: true).or(where(creator: user)).or(where(id: user.project_accesses.select(:project_id)))
      end
    }

    scope :visible_to_the_joined_user, -> { where(<<~SQL.squish) }
      (users.role = 'guest' AND EXISTS (SELECT 1 FROM project_guests WHERE project_guests.project_id = projects.id AND project_guests.user_id = users.id))
      OR (users.role = 'owner' AND projects.account_id = users.account_id)
      OR (users.role = 'member' AND ((projects.account_id = users.account_id AND projects.all_access) OR projects.creator_id = users.id
        OR EXISTS (SELECT 1 FROM project_accesses WHERE project_accesses.project_id = projects.id AND project_accesses.user_id = users.id)))
    SQL
  end

  def invite_only?
    !all_access?
  end

  def admits_guests?
    !hq?
  end

  def visible_to?(user)
    self.class.visible_to(user).exists?(id)
  end

  def viewers
    User.seeing(Project.where(id: id))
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
