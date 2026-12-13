class Chat::GuestShare < ApplicationRecord
  belongs_to :chat
  belongs_to :creator, class_name: "User", optional: true, default: -> { Current.user }

  validate :chat_admits_guests, on: :create

  after_destroy_commit -> { chat.account.guests.each(&:reconnect_streams) }

  private
    def chat_admits_guests
      if !chat.project_id? || !chat.conversation?
        errors.add :base, "Only project chats can be shown to guests."
      elsif !chat.project.admits_guests?
        errors.add :base, "The project everyone is in can’t be shown to guests, because it can’t have guests."
      end
    end
end
