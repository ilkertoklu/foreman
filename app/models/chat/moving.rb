module Chat::Moving
  extend ActiveSupport::Concern

  included do
    validates :project, absence: { message: "can’t be changed because agent runs stay with their agent" }, if: :run?, on: :move

    after_update_commit :reconnect_former_readers, if: -> { saved_change_to_project_id? && (project_id_before_last_save || agent_id) }
  end

  def movable_by?(user)
    editable_by?(user) && conversation?
  end

  def move_to(project)
    return true if project == self.project

    self.project = project

    transaction do
      save(context: :move).tap { hide_from_guests if it }
    end
  end

  private
    def reconnect_former_readers
      account.users.active.where.not(id: creator_id).reconnect_streams
    end
end
