module User::Budgeted
  extend ActiveSupport::Concern

  included do
    has_many :credit_charges, dependent: :nullify
  end

  def monthly_credit_budget
    account.member_credit_budget
  end

  def credits_spent(period = Time.current.all_month)
    credit_charges.where(created_at: period).sum(:amount)
  end

  def credit_usage
    @credit_usage ||= User::CreditUsage.new(self)
  end

  def over_budget?
    Foreman.billing? && monthly_credit_budget.present? && credits_spent >= monthly_credit_budget
  end
end
