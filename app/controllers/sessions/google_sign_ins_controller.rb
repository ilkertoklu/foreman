class Sessions::GoogleSignInsController < ApplicationController
  include OauthState

  disallow_account_scope
  require_unauthenticated_access
  before_action :ensure_available

  def create
    redirect_to sign_in.authorization_url(state: start_oauth(:google_sign_in_state)), allow_other_host: true
  end

  def show
    if !oauth_state_matches?(:google_sign_in_state)
      redirect_to new_session_path, alert: "The sign-in request didn’t match. Try again."
    elsif params[:error].present? || params[:code].blank?
      redirect_to new_session_path, alert: "Signing in with Google didn’t work. Try again, or sign in with your email."
    else
      identity = Identity.create_or_find_by!(email_address: sign_in.email_address_for(params[:code]))
      start_new_session_for identity
      redirect_to after_sign_in_url(newcomer: identity.previously_new_record?)
    end
  rescue GoogleSignIn::Error, ActiveRecord::RecordInvalid => error
    redirect_to new_session_path, alert: "Signing in with Google didn’t work: #{error.message.lines.first&.strip}"
  end

  private
    def ensure_available
      redirect_to new_session_path unless GoogleSignIn.available?
    end

    def sign_in
      GoogleSignIn.new(redirect_uri: session_google_sign_in_url(script_name: ""))
    end
end
