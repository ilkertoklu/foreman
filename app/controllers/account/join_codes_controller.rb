class Account::JoinCodesController < ApplicationController
  require_owner

  def update
    Current.account.regenerate_join_code
    redirect_to users_path, notice: "Renewed the join link. The old one no longer works."
  end
end
