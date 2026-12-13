class Account::IncinerationJob < ApplicationJob
  def perform(account)
    account.incinerate
  end
end
