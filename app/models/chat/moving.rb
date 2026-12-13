module Chat::Moving
  extend ActiveSupport::Concern

  included do
    validates :project, absence: { message: "can’t be changed because agent runs stay with their agent" }, if: :run?, on: :move
  end

  def movable_by?(user)
    editable_by?(user) && conversation?
  end

  def move_to(project)
    return true if project == self.project

    readers_before = self.project || agent
    self.project = project

    moved = transaction do
      save(context: :move).tap { hide_from_guests if it }
    end

    moved.tap { reconnect_former_readers if it && readers_before }
  end

  private
    def reconnect_former_readers
      account.users.active.where.not(id: creator_id).each(&:reconnect_streams)
    end
end
