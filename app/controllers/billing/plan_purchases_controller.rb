class Billing::PlanPurchasesController < ApplicationController
  include ChecksOut

  def create
    check_out Current.account.purchases.for_plan(Plan.find(params.expect(:plan)).key, seats: Current.account.seats)
  end
end
