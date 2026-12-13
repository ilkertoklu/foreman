module Chat::Shelving
  extend ActiveSupport::Concern

  included do
    scope :pinned, -> { where.not(pinned_at: nil) }
    scope :unpinned, -> { where(pinned_at: nil) }
    scope :archived, -> { where.not(archived_at: nil) }
    scope :unarchived, -> { where(archived_at: nil) }
    scope :pinned_first, -> { order(Arel.sql("chats.pinned_at IS NULL"), pinned_at: :desc, updated_at: :desc) }
    scope :pinned_conversations, -> { conversations.unarchived.pinned.order(pinned_at: :desc) }
    scope :unpinned_conversations, -> { conversations.unarchived.unpinned.recent }
  end

  def pinned?
    pinned_at.present?
  end

  def archived?
    archived_at.present?
  end

  def pin
    update!(pinned_at: pinned_at || Time.current)
  end

  def unpin
    update!(pinned_at: nil)
  end

  def archive
    update!(archived_at: archived_at || Time.current, pinned_at: nil)
  end

  def unarchive
    update!(archived_at: nil)
  end
end
