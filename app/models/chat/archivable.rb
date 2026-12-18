module Chat::Archivable
  extend ActiveSupport::Concern

  included do
    has_one :archival, dependent: :delete

    scope :archived, -> { joins(:archival) }
    scope :unarchived, -> { where.missing(:archival) }
  end

  def archived?
    archival.present?
  end

  def archive_by(user)
    transaction do
      unpin
      Chat::Archival.create_or_find_by!(chat: self) { it.creator = user }
    end
    reload_archival
  end

  def unarchive
    archival&.destroy!
    reload_archival
  end
end
