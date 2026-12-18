module Chat::Pinnable
  extend ActiveSupport::Concern

  included do
    has_one :pin, dependent: :delete

    scope :pinned, -> { joins(:pin) }
    scope :unpinned, -> { where.missing(:pin) }
    scope :pinned_first, -> { left_joins(:pin).order(Chat::Pin.arel_table[:created_at].desc.nulls_last, updated_at: :desc) }
    scope :pinned_conversations, -> { conversations.unarchived.pinned.merge(Chat::Pin.order(created_at: :desc)) }
    scope :unpinned_conversations, -> { conversations.unarchived.unpinned.recent }
  end

  def pinned?
    pin.present?
  end

  def pin_by(user)
    Chat::Pin.create_or_find_by!(chat: self) { it.creator = user }
    reload_pin
  end

  def unpin
    pin&.destroy!
    reload_pin
  end
end
