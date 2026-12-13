module ChecksOut
  extend ActiveSupport::Concern

  included do
    require_owner
  end

  private
    def check_out(purchase)
      if gateway = PaymentGateway.current
        purchase.update!(gateway: gateway.name)
        redirect_to gateway.checkout_path(purchase, self)
      else
        redirect_to billing_path, alert: "Online payment isn’t available yet. Get in touch with us for a plan or credits."
      end
    end
end
