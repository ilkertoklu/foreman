class TeamsConversation < ApplicationRecord
  include TeamsBot::Replying

  FRESH_AFTER = 4.hours
  NEW_CHAT = /\A\/?new( chat)?[.!]?\z/i
  GREETING = "Hi, I’m Foreman. Write your question and I’ll answer it as a chat in your Foreman account. To start over, write “new”."

  belongs_to :identity
  belongs_to :user
  belongs_to :chat, optional: true

  class << self
    def receive(activity)
      if activity.bot_added_to_personal_chat?
        TeamsBot.deliver(activity.service_url, activity.conversation_id, type: "message", text: GREETING)
      elsif activity.message?
        if (identity = identity_for(activity)) && (user = identity.users.active.not_guest.order(updated_at: :desc).first)
          conversation = identity.teams_conversations.create_or_find_by!(conversation_id: activity.conversation_id) do
            it.user, it.service_url = user, activity.service_url
          end
          conversation.user = user unless identity.users.active.not_guest.exists?(conversation.user_id)
          conversation.update! service_url: activity.service_url, reply_to_id: activity.id
          conversation.hear activity.text
        else
          TeamsBot.deliver activity.service_url, activity.conversation_id, type: "message", textFormat: "markdown", replyToId: activity.id,
            text: "I don’t know who you are yet. [Sign in to Foreman with Microsoft](#{sign_in_url}) once, then write here again."
        end
      end
    end

    private
      def identity_for(activity)
        if activity.tenant_id.present? && activity.sender_id.present?
          Identity.find_by(microsoft_tenant_id: activity.tenant_id, microsoft_user_id: activity.sender_id)
        end
      end

      def sign_in_url
        Rails.application.routes.url_helpers.new_session_url(script_name: "", **Rails.application.config.action_mailer.default_url_options)
      end
  end

  def hear(text)
    if text.match?(NEW_CHAT)
      update! chat: nil
      say "I’ve started a new chat. Write your question."
    elsif text.blank?
      say "For now I can only read written messages."
    elsif continuing?
      continue text
    else
      start text
    end
  end

  def reply(from: nil)
    return unless awaiting_reply? && chat

    if chat.idle?
      say "#{answer(from)}\n\n[Open in Foreman](#{chat.url})" unless chat.stopped?
      update! awaiting_reply: false
    elsif (question = Chat::Question.waiting_in(chat))
      say "I have a question before I go on:\n\n#{question.to_plain_text}\n\n[Answer in Foreman](#{question.url})"
    elsif (service = chat.service_waiting_to_connect)
      say "I need a #{service.name} connection to go on: [Connect it in Foreman](#{chat.url})"
    elsif chat.waiting_for_approval?
      say "I need your approval to go on: [Approve in Foreman](#{chat.url})"
    elsif chat.failed?
      say "#{chat.reply_error} [Open the chat in Foreman](#{chat.url})"
      update! awaiting_reply: false
    end
  end

  private
    def continuing?
      chat && chat.creator == user && chat.updated_at.after?(FRESH_AFTER.ago)
    end

    def start(text)
      if (model = ChatModel.default_for(user))
        update! chat: user.chats.create!(account: user.account, creator: user, model: model.id, provider: model.provider), awaiting_reply: true
        keep_typing
        chat.post text
      else
        say "There’s no model you can use. Ask the account owner to turn one on."
      end
    end
end
