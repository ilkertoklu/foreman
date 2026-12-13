class Billing::SubscriptionsController < ApplicationController
  require_owner

  def destroy
    subscription.cancel
    redirect_to billing_path, notice: "Your plan won’t renew at the end of this period. Your remaining credits stay good until then."
  end

  private
    def subscription
      Current.account.subscription or raise ActiveRecord::RecordNotFound
    end
end
