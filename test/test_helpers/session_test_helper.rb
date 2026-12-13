module SessionTestHelper
  def sign_in_as(identity)
    cookies[:session_token] = session_cookie_for(identity)
  end

  def within_account(account)
    self.default_url_options = { script_name: account.slug }
  end

  private
    def session_cookie_for(identity)
      cookie_jar = ActionDispatch::TestRequest.create.cookie_jar
      cookie_jar.signed[:session_token] = identity.sessions.create!.signed_id
      cookie_jar[:session_token]
    end
end
