class SessionsController < ApplicationController
  disallow_account_scope
  require_unauthenticated_access except: :destroy
  rate_limit to: 10, within: 3.minutes, only: :create, name: "by_ip",
    with: -> { redirect_to new_session_path, alert: "That’s too many tries. Try again in a few minutes." }
  rate_limit to: 5, within: 15.minutes, only: :create, name: "by_email", by: -> { params[:email_address].to_s.strip.downcase },
    with: -> { redirect_to new_session_path, alert: "We’ve sent too many codes to this address. Try again in a few minutes." }

  before_action :set_destination, only: %i[ new create ]

  def new
  end

  def create
    identity = Identity.create_or_find_by(email_address: params[:email_address].to_s)

    if identity.persisted?
      magic_link = identity.send_magic_link(purpose: identity.previously_new_record? ? :sign_up : :sign_in)
      session[:email_address_pending_authentication] = identity.email_address
      flash[:magic_link_code] = magic_link.code if Rails.env.development?
      redirect_to session_magic_link_path
    else
      @email_address, @refused = params[:email_address], true
      render :new, status: :unprocessable_content
    end
  end

  def destroy
    terminate_session
    redirect_to new_session_path
  end

  private
    def set_destination
      return_to = URI(session[:return_to_after_authenticating].to_s)
      @recipe = Agent::Recipe.find_by(key: Rack::Utils.parse_query(return_to.query)["recipe"])
      @joining = account_to_join(return_to.path) if return_to.path.present?
    rescue URI::InvalidURIError
    end

    def account_to_join(path)
      route = Rails.application.routes.recognize_path(path)
      Account.find_by(join_code: route[:join_code]) if route[:controller] == "joins"
    rescue ActionController::RoutingError
    end
end
