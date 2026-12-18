class Phone < ApplicationRecord
  LINK_CODE_EXPIRATION = 15.minutes
  REPLY_WINDOW = 24.hours
  CONVERSATION_GAP = 6.hours
  NEW_CHAT_COMMAND = "new"

  belongs_to :user
  has_many :whatsapp_conversations, dependent: :delete_all

  scope :linked, -> { where.not(number: nil) }

  def self.link(code, number)
    if phone = where(link_code_expires_at: Time.current..).find_by(link_code: code)
      transaction do
        where(number: number).where.not(id: phone.id).destroy_all
        phone.update! number: number, link_code: nil, link_code_expires_at: nil, last_message_at: Time.current
      end
      phone
    end
  end

  def start_linking
    update! link_code: SecureRandom.base58(10), link_code_expires_at: LINK_CODE_EXPIRATION.from_now
  end

  def linking?
    link_code.present? && link_code_expires_at.future?
  end

  def linked?
    number.present?
  end

  def link_message
    "Foreman link code: #{link_code}"
  end

  def display_number
    "+#{number}"
  end

  def ask(content, files: [])
    posted =
      if content.strip.casecmp?(NEW_CHAT_COMMAND) && files.empty?
        start_over
      elsif (chat = current_chat)
        continue chat, content, files
      else
        start_chat content, files
      end
    files.each(&:purge) unless posted
  end

  def say(text)
    if in_reply_window?
      Whatsapp.send_text number, text
    else
      Rails.logger.info "WhatsApp reply to phone #{id} held back: the 24-hour window has closed"
    end
  end

  private
    def in_reply_window?
      last_message_at&.after?(REPLY_WINDOW.ago)
    end

    def current_chat
      whatsapp_conversations.joins(:chat).where(chats: { updated_at: CONVERSATION_GAP.ago.. }).order(:created_at).last&.chat
    end

    def start_over
      whatsapp_conversations.delete_all
      say "Okay, your next message starts a new chat."
      false
    end

    def continue(chat, content, files)
      chat.post content, files: files
      chat.whatsapp_conversation.reply_later if chat.waiting_for_approval?
      true
    end

    def start_chat(content, files)
      if model = ChatModel.find_or_default_for(user, nil)
        chat = user.chats.create!(model: model.id, provider: model.provider)
        whatsapp_conversations.create! chat: chat
        chat.post content, files: files
        true
      else
        say ChatModel::NONE_AVAILABLE
        false
      end
    end
end
