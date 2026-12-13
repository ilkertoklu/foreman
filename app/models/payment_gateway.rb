module PaymentGateway
  def self.current
    Simulated if Rails.env.local?
  end

  module Simulated
    extend self

    def name = "simulated"

    def checkout_path(purchase, routes)
      routes.billing_purchase_simulation_path(purchase)
    end

    def charge_renewal(purchase)
      "sim_#{SecureRandom.hex(6)}"
    end
  end
end
