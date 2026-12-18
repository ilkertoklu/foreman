module Account::Credits
  extend ActiveSupport::Concern

  class Exhausted < RubyLLM::Error; end
  class FreeLimitReached < RubyLLM::Error; end
  class BudgetExceeded < RubyLLM::Error; end

  CREDITS_EXHAUSTED_NOTICE_INTERVAL = 1.day

  included do
    has_many :credit_grants, dependent: :delete_all
    has_many :credit_charges, dependent: :delete_all
    has_many :usages, as: :owner, class_name: "RubyLLM::ActiveRecord::Usage", dependent: :delete_all

    validates :member_credit_budget, numericality: { greater_than: 0 }, allow_nil: true
  end

  def credit_balance
    credit_grants.active.sum(:remaining)
  end

  def grant_credits(amount, source:, expires_at:, purchase: nil)
    credit_grants.create!(amount: amount, source: source, expires_at: expires_at, purchase: purchase)
  end

  def can_spend?(chat_model)
    return true unless Foreman.billing?

    if chat_model&.free?
      free_requests_today < Plan::FREE_REQUESTS_PER_DAY
    else
      credit_balance.positive?
    end
  end

  def charge_usage
    return unless Foreman.billing?

    with_lock do
      usages = uncharged_usages.to_a
      chats_by_id = chats.where(id: usages.filter_map { it.chat_id if it.chat_type == "Chat" }).index_by(&:id)

      usages.each do |usage|
        amount = credits_for(usage)
        draw_down(amount)
        chat = chats_by_id[usage.chat_id] if usage.chat_type == "Chat"
        credit_charges.create!(usage: usage, chat: chat, user_id: chat&.creator_id, amount: amount)
      end
    end
  end

  def charge_usage_to(user, workflow:, chat: nil)
    RubyLLM.workflow(workflow) do |run|
      yield.tap do
        charge_usage
        credit_charges.where(usage_id: usages.where(workflow_id: run.id).select(:id)).update_all(user_id: user.id, chat_id: chat&.id)
      end
    end
  end

  def notify_credits_exhausted
    unnotified = self.class.where(id: id, credits_exhausted_notified_at: [ nil, ...CREDITS_EXHAUSTED_NOTICE_INTERVAL.ago ])

    if unnotified.update_all(credits_exhausted_notified_at: Time.current) == 1
      AccountMailer.credits_exhausted(self).deliver_later
    end
  end

  def grant_trial_credits_for(owner_identity)
    if Foreman.billing? && owner_identity.claim_trial
      grant_credits Plan::TRIAL_CREDITS, source: :trial, expires_at: Plan::TRIAL_LENGTH.from_now
    end
  end

  def credits_spent(period = Time.current.all_month)
    credit_charges.where(created_at: period).sum(:amount)
  end

  private
    def free_requests_today
      usages.where(model: ChatModel.free_ids, operation: "chat", created_at: Time.current.all_day).count
    end

    def uncharged_usages
      usages.where(id: credit_charges.maximum(:usage_id).to_i.next..).order(:id)
    end

    def credits_for(usage)
      ChatModel.free_ids.include?(usage.model) ? 0 : ((usage.total_cost.to_d + web_search_cost(usage)) * Plan::CREDITS_PER_DOLLAR).round(6)
    end

    def web_search_cost(usage)
      searches = usage.server_tool_use.to_h["web_search_requests"].to_i
      searches.zero? ? 0 : searches * ChatModel.web_search_price(usage.provider).to_d
    end

    def draw_down(amount)
      credit_grants.spendable.expiring_first.each do |grant|
        break unless amount.positive?

        taken = [ grant.remaining, amount ].min
        grant.update!(remaining: grant.remaining - taken)
        amount -= taken
      end
    end
end
