module TeamsBot::Replying
  extend ActiveSupport::Concern

  TYPING_INTERVAL = 3.seconds
  MESSAGE_LIMIT = 12_000

  def reply_later(from: nil)
    TeamsBot::ReplyJob.perform_later(self, from: from) if awaiting_reply?
  end

  def keep_typing
    if awaiting_reply? && !@typed_at&.after?(TYPING_INTERVAL.ago)
      @typed_at = Time.current
      TeamsBot.deliver service_url, conversation_id, type: "typing"
    end
  rescue TeamsBot::Error
  end

  private
    def continue(text)
      update! awaiting_reply: true
      keep_typing
      chat.post text
      reply_later if chat.waiting_for_approval?
    end

    def say(text)
      TeamsBot.deliver service_url, conversation_id, { type: "message", text: text, textFormat: "markdown", replyToId: reply_to_id }.compact
    end

    def answer(from)
      text = chat.answers_since(from || chat.messages.questions.maximum(:id))
      text.length > MESSAGE_LIMIT ? "#{text.first(MESSAGE_LIMIT)}…\n\n(The rest is in Foreman.)" : text
    end
end
