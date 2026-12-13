class Billing::TopUpsController < ApplicationController
  include ChecksOut

  def create
    check_out Current.account.purchases.for_top_up
  end
end
