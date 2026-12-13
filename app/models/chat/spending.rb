module Chat::Spending
  extend ActiveSupport::Concern

  def credits_spent
    credit_charges.sum(:amount)
  end

  def charge_and_check_credits
    account.charge_usage
    unless account.can_spend?(chat_model)
      raise chat_model&.free? ? Account::Credits::FreeLimitReached : Account::Credits::Exhausted
    end
    raise Account::Credits::BudgetExceeded if !chat_model&.free? && creator.over_budget?
  end

  def context_used_percent
    window = model&.context_window
    tokens = ruby_llm_usages.where(operation: "chat", status: "succeeded").order(:id).last&.tokens
    return unless window.to_i.positive? && tokens

    used = [ tokens.input, tokens.cache_read, tokens.cache_write, tokens.output ].compact.sum
    [ (used * 100.0 / window).ceil, 100 ].min
  end
end
