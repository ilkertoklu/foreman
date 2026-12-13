class GoogleSignIn
  class Error < StandardError; end

  AUTHORIZE = "https://accounts.google.com/o/oauth2/v2/auth"
  TOKEN = "https://oauth2.googleapis.com/token"
  USERINFO = "https://openidconnect.googleapis.com/v1/userinfo"
  SCOPES = %w[ openid email profile ].freeze
  TIMEOUT = 15.seconds

  def self.available?
    Integration.find(:google_drive).client_credentials.values.all?(&:present?)
  end

  def initialize(redirect_uri:)
    @redirect_uri = redirect_uri
    @client_id, @client_secret = Integration.find(:google_drive).client_credentials.values_at(:client_id, :client_secret)
  end

  def authorization_url(state:)
    query = { client_id: @client_id, response_type: "code", redirect_uri: @redirect_uri, scope: SCOPES.join(" "), state: state, prompt: "select_account" }
    "#{AUTHORIZE}?#{query.to_query}"
  end

  def email_address_for(code)
    me = JSON.parse(http.get(USERINFO, nil, "Authorization" => "Bearer #{access_token(code)}").body)
    raise Error, "Your Google account has no verified email address" unless me["email"].present? && me["email_verified"].in?([ true, "true" ])

    me["email"]
  rescue JSON::ParserError, Faraday::Error
    raise Error, "Google couldn’t be reached"
  end

  private
    def access_token(code)
      params = { grant_type: "authorization_code", code: code, redirect_uri: @redirect_uri, client_id: @client_id, client_secret: @client_secret }
      JSON.parse(http.post(TOKEN, params.to_query).body)["access_token"] or raise Error, "The Google sign-in couldn’t be verified"
    end

    def http
      Upstream.http(timeout: TIMEOUT)
    end
end
