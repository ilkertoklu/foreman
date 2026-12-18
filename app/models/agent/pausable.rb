module Agent::Pausable
  extend ActiveSupport::Concern

  included do
    has_one :pause, dependent: :destroy

    scope :active, -> { where.missing(:pause) }
  end

  def paused?
    pause.present?
  end

  def pause_by(user)
    Agent::Pause.create_or_find_by!(agent: self) { it.creator = user }
    reload_pause
  end

  def resumable?
    !creator.deactivated?
  end

  def resume
    resumed = transaction do
      pause&.destroy!
      update(next_run_at: nil) || raise(ActiveRecord::Rollback)
    end
    reload_pause
    resumed.present?
  end
end
