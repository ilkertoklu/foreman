class BillingsController < ApplicationController
  require_owner

  def show
    @account = Current.account
    @subscription, @plans = @account.active_subscription, Plan.all
    @credits_spent, @credit_balance = @account.credits_spent, @account.credit_balance
    @seats = @account.seats
    @default_model = @account.default_chat_model
    @usage = Account::UsageReport.new(@account)
    @purchases = @account.purchases.recent.limit(10)
  end
end
