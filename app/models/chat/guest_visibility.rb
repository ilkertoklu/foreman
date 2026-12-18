module Chat::GuestVisibility
  extend ActiveSupport::Concern

  included do
    has_one :guest_share, dependent: :delete

    scope :shown_to_guests, -> { joins(:guest_share) }
  end

  class_methods do
    def shown_to_guest(user)
      conversations.shown_to_guests.where(account: user.account, project_id: user.invited_project_ids)
    end
  end

  def shown_to_guests?
    guest_share.present?
  end

  def show_to_guests
    Chat::GuestShare.create_or_find_by(chat: self).tap { errors.merge!(it.errors) }
    reload_guest_share
    shown_to_guests?
  end

  def hide_from_guests
    guest_share&.destroy!
    reload_guest_share
  end

  private
    def guest_viewer
      User.new(account: account, role: :guest)
    end
end
