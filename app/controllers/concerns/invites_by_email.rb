module InvitesByEmail
  extend ActiveSupport::Concern

  ADDRESS_LIMIT = 20

  included do
    require_owner
    rate_limit to: 5, within: 10.minutes, by: -> { Current.user.id }, scope: :invitations,
      with: -> { redirect_to users_path, alert: "You’ve sent a lot of invitations in a short time. Try again in a little while." }
    before_action :set_identities
  end

  private
    def set_identities
      @identities = Identity.for_typed_addresses(params[:email_addresses], limit: ADDRESS_LIMIT)
      redirect_to users_path, alert: "Enter a valid email address." if @identities.none?
    end
end
