class Billing::SimulationsController < ApplicationController
  require_owner
  before_action :set_purchase

  def show
  end

  def create
    @purchase.complete(reference: "sim_#{SecureRandom.hex(6)}")
    redirect_to billing_path, notice: "Payment received: #{@purchase.description}."
  end

  private
    def set_purchase
      @purchase = Current.account.purchases.pending.find(params[:purchase_id])
    end
end
