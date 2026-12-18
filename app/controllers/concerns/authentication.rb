module Authentication
  extend ActiveSupport::Concern

  included do
    before_action :require_account
    before_action :require_authentication
    before_action :require_membership
    helper_method :authenticated?
  end

  class_methods do
    def require_unauthenticated_access(**options)
      allow_unauthenticated_access(**options)
      before_action :redirect_authenticated_identity, **options
    end

    def allow_unauthenticated_access(**options)
      skip_before_action :require_authentication, **options
      skip_before_action :require_membership, **options, raise: false
      before_action :resume_session, **options
    end

    def disallow_account_scope(**options)
      skip_before_action :require_account, **options
      skip_before_action :require_membership, **options, raise: false
      before_action :redirect_tenanted_request, **options
    end
  end

  private
    def authenticated?
      Current.identity.present?
    end

    def require_account
      if Current.account.nil?
        if request.script_name.present?
          raise ActiveRecord::RecordNotFound
        else
          redirect_to session_menu_url(script_name: "")
        end
      end
    end

    def require_authentication
      resume_session || request_authentication
    end

    def require_membership
      raise ActiveRecord::RecordNotFound unless Current.user
    end

    def resume_session
      Current.session ||= Session.active.find_signed(cookies.signed[:session_token])&.resume
    end

    def request_authentication
      if request.format.json?
        head :unauthorized
      elsif prefetch?
        refuse_prefetch_as :unauthorized
      else
        session[:return_to_after_authenticating] = request.url if request.get? || request.head?
        redirect_to new_session_url(script_name: "")
      end
    end

    def after_authentication_url
      session.delete(:return_to_after_authenticating) || session_menu_url(script_name: "")
    end

    def after_sign_in_url(newcomer:)
      if newcomer && !on_the_way_somewhere?
        new_signup_path
      else
        after_authentication_url
      end
    end

    def on_the_way_somewhere?
      session[:return_to_after_authenticating].present?
    end

    def start_new_session_for(identity)
      identity.sessions.create!(user_agent: request.user_agent, ip_address: request.remote_ip).tap do |session|
        Current.session = session
        cookies.signed.permanent[:session_token] = { value: session.signed_id, httponly: true, same_site: :lax }
      end
    end

    def terminate_session
      Current.session&.destroy
      cookies.delete(:session_token)
    end

    def redirect_authenticated_identity
      redirect_to session_menu_url(script_name: "") if authenticated?
    end

    def redirect_tenanted_request
      redirect_to request.original_fullpath.delete_prefix(request.script_name).sub(%r{\A/+}, "/") if request.script_name.present?
    end
end
