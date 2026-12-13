module OauthState
  private
    def start_oauth(key)
      session[key] = SecureRandom.urlsafe_base64(32)
    end

    def oauth_state_matches?(key)
      expected = session.delete(key)
      expected.present? && ActiveSupport::SecurityUtils.secure_compare(params[:state].to_s, expected)
    end
end
