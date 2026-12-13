class WhatsappConversation < ApplicationRecord
  belongs_to :chat
  belongs_to :phone

  def reply_later(from: nil)
    WhatsappConversation::ReplyJob.perform_later(self, from: from)
  end

  def reply(from: nil, sent: 0)
    replies(from).drop(sent).each do |text|
      phone.say text
      yield if block_given?
    end
  end

  private
    def replies(from)
      if chat.idle?
        chat.stopped? ? [] : answer_messages(from || chat.messages.questions.maximum(:id))
      elsif (question = Chat::Question.waiting_in(chat))
        [ "I have a question before I go on:\n#{question.to_plain_text}\nTo answer: #{question.url}" ]
      elsif (service = chat.service_waiting_to_connect)
        [ "I need #{service.name} connected to go on. Connect it in Foreman: #{chat.url}" ]
      elsif chat.waiting_for_approval?
        [ "I need your approval before I go on: #{chat.url}" ]
      elsif chat.failed?
        [ chat.reply_error ]
      else
        []
      end
    end

    def answer_messages(from)
      text = Whatsapp::Text.new(chat.answers_since(from))
      ending = "Files and the full chat: #{chat.url}" if text.cut? || new_files?(from)
      text.messages(ending: ending)
    end

    def new_files?(from)
      asked_at = chat.messages.where(id: from).pick(:created_at)
      asked_at && chat.made_files.values.flatten.any? { it.created_at >= asked_at }
    end
end
