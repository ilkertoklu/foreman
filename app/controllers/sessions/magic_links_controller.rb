class Sessions::MagicLinksController < ApplicationController
  disallow_account_scope
  require_unauthenticated_access
  before_action :require_pending_email_address
  rate_limit to: 10, within: 15.minutes, only: :create, name: "by_ip",
    with: -> { redirect_to session_magic_link_path, alert: "That’s too many tries. Try again in 15 minutes." }
  rate_limit to: 10, within: 15.minutes, only: :create, name: "by_email", by: -> { session[:email_address_pending_authentication] },
    with: -> { redirect_to session_magic_link_path, alert: "That’s too many tries. Try again in 15 minutes." }

  def show
  end

  def create
    identity = Identity.find_by(email_address: pending_email_address)

    if identity && (magic_link = identity.magic_links.consume(params[:code].to_s))
      session.delete(:email_address_pending_authentication)
      start_new_session_for identity
      redirect_to after_sign_in_url(newcomer: magic_link.for_sign_up?)
    else
      identity&.magic_links&.record_failed_attempt
      @refused = true
      render :show, status: :unprocessable_content
    end
  end

  private
    def pending_email_address
      session[:email_address_pending_authentication]
    end
    helper_method :pending_email_address

    def require_pending_email_address
      redirect_to new_session_path unless pending_email_address
    end
end
