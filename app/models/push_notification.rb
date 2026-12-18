class PushNotification
  EVENTS = %w[ decisions chat_finished run_failed ].freeze
  BATCH_WINDOW = 2.minutes

  class << self
    def configured?
      vapid_public_key.present? && vapid_private_key.present?
    end

    def vapid_public_key
      setting(:public_key)
    end

    def vapid
      { subject: setting(:subject).presence || "mailto:#{Rails.application.config.x.support_email}", public_key: vapid_public_key, private_key: vapid_private_key }
    end

    def answer_ended(chat)
      return unless configured?

      if chat.waiting_for_approval?
        chat.deciders.each { decisions_waiting(it) } unless chat.agent_keeps_quiet?
      elsif chat.run?
        run_ended(chat)
      elsif (chat.failed? || (chat.idle? && !chat.stopped?)) && chat.teams_conversation.nil? && chat.whatsapp_conversation.nil?
        new(chat.creator, :chat_finished, path: path_to(chat)).deliver_later
      end
    end

    def remind_of_waiting_decisions(user)
      new(user, :decisions).deliver_later if user.pending_decisions.exists?
    end

    private
      def run_ended(chat)
        return if chat.agent.nil? || chat.rehearsal? || chat.agent_keeps_quiet?

        if chat.failed?
          new(chat.creator, :run_failed, path: path_to(chat)).deliver_later
        elsif chat.idle? && !chat.stopped? && chat.agent.notifies_every_run?
          new(chat.creator, :chat_finished, path: path_to(chat)).deliver_later
        end
      end

      def decisions_waiting(user)
        return unless user.wants_push?(:decisions)

        now, last = Time.current, User.where(id: user.id).pick(:decisions_pushed_at)
        if last.nil? || last <= now - BATCH_WINDOW
          new(user, :decisions).deliver_later if claim_decisions_push(user, last, now)
        elsif last <= now
          due = last + BATCH_WINDOW
          DecisionsJob.set(wait_until: due).perform_later(user) if claim_decisions_push(user, last, due)
        end
      end

      def setting(name)
        ENV["VAPID_#{name.upcase}"].presence || Rails.application.credentials.dig(:vapid, name)
      end

      def vapid_private_key
        setting(:private_key)
      end

      def claim_decisions_push(user, from, to)
        User.where(id: user.id, decisions_pushed_at: from).update_all(decisions_pushed_at: to) == 1
      end

      def path_to(chat)
        Rails.application.routes.url_helpers.chat_path(chat, script_name: chat.account.slug)
      end
  end

  attr_reader :user, :event, :path

  def initialize(user, event, path: nil)
    @user, @event = user, event.to_s
    @path = path || Rails.application.routes.url_helpers.decisions_path(script_name: user.account.slug)
  end

  def payload
    { account: user.account.name, event: event, path: path }
  end

  def deliver_later
    return unless self.class.configured? && user.wants_push?(event) && !user.deactivated?

    ActiveJob.perform_all_later(user.push_subscriptions.map { PushSubscription::DeliveryJob.new(it, payload) })
  end
end
