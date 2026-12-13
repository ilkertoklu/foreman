class Sessions::MicrosoftSignInsController < ApplicationController
  include OauthState

  disallow_account_scope
  require_unauthenticated_access
  before_action :ensure_available

  def create
    redirect_to sign_in.authorization_url(state: start_oauth(:microsoft_sign_in_state)), allow_other_host: true
  end

  def show
    if !oauth_state_matches?(:microsoft_sign_in_state)
      redirect_to new_session_path, alert: "The sign-in request didn’t match. Try again."
    elsif params[:error].present? || params[:code].blank?
      redirect_to new_session_path, alert: "Signing in with Microsoft didn’t work. Try again, or sign in with your email."
    else
      profile = sign_in.profile_for(params[:code])
      identity = Identity.for_microsoft_account(profile)
      newcomer = identity.previously_new_record?
      identity.link_microsoft_account(profile)
      start_new_session_for identity
      redirect_to after_sign_in_url(newcomer: newcomer)
    end
  rescue MicrosoftSignIn::Error, ActiveRecord::RecordInvalid => error
    redirect_to new_session_path, alert: "Signing in with Microsoft didn’t work: #{error.message.lines.first&.strip}"
  end

  private
    def ensure_available
      redirect_to new_session_path unless MicrosoftSignIn.available?
    end

    def sign_in
      MicrosoftSignIn.new(redirect_uri: session_microsoft_sign_in_url(script_name: ""))
    end
end
