class MicrosoftSignIn
  class Error < StandardError; end

  Profile = Data.define(:email_address, :tenant_id, :user_id, :email_verified) do
    def verified_email_address
      email_verified ? email_address : raise(Error, "Your email address’s domain isn’t verified in your Microsoft organization")
    end
  end
  Organization = Data.define(:tenant_id, :name)

  AUTHORITY = "https://login.microsoftonline.com/common/oauth2/v2.0/"
  GRAPH = "https://graph.microsoft.com/v1.0/"
  SCOPES = %w[ openid email profile User.Read ].freeze
  PERSONAL_ACCOUNTS_TENANT_ID = "9188040d-6c67-4c5b-b112-36a304b66dad"

  def self.available?
    Integration.find(:microsoft).oauth_ready?
  end

  def initialize(redirect_uri:)
    @redirect_uri = redirect_uri
    @client_id, @client_secret = Integration.find(:microsoft).client_credentials.values_at(:client_id, :client_secret)
  end

  def authorization_url(state:, prompt: "select_account")
    query = { client_id: @client_id, response_type: "code", response_mode: "query", redirect_uri: @redirect_uri,
              scope: SCOPES.join(" "), state: state, prompt: prompt }
    "#{AUTHORITY}authorize?#{query.to_query}"
  end

  def profile_for(code)
    tokens = tokens_for(code)
    tenant_id = tenant_in(tokens["id_token"]) or raise Error, "The Microsoft sign-in couldn’t be verified"
    me = graph("me", tokens["access_token"])
    user_id = me["id"].presence or raise Error, "The Microsoft sign-in couldn’t be verified"
    email_address = me["mail"].presence || me["userPrincipalName"].presence or raise Error, "Your Microsoft account has no email address"

    Profile.new(email_address: email_address, tenant_id: tenant_id, user_id: user_id,
                email_verified: owns_address?(tenant_id, email_address, tokens["access_token"]))
  rescue JSON::ParserError, Faraday::Error
    raise Error, "Microsoft couldn’t be reached"
  end

  def organization_for(code)
    tokens = tokens_for(code)
    tenant_id = tenant_in(tokens["id_token"]) or raise Error, "This Microsoft account doesn’t belong to an organization"
    organization = graph("organization", tokens["access_token"], "$select" => "displayName")

    Organization.new(tenant_id: tenant_id, name: Array(organization["value"]).first&.dig("displayName").presence || "Microsoft 365")
  rescue JSON::ParserError, Faraday::Error
    raise Error, "Microsoft couldn’t be reached"
  end

  private
    def tokens_for(code)
      params = { grant_type: "authorization_code", code: code, redirect_uri: @redirect_uri, scope: SCOPES.join(" "),
                 client_id: @client_id, client_secret: @client_secret }
      body = JSON.parse(Integration::Microsoft.http(AUTHORITY).post("token", params.to_query).body)
      body["access_token"] ? body : raise(Error, "The Microsoft sign-in couldn’t be verified")
    end

    def tenant_in(id_token)
      JSON.parse(Base64.urlsafe_decode64(id_token.to_s.split(".")[1].to_s))["tid"].presence
    rescue ArgumentError, JSON::ParserError
      nil
    end

    # A work account's address can be set to anything by its tenant's admin; only a domain the tenant has proven it owns
    # (or a personal account, whose addresses Microsoft confirms) ties the address to this person.
    def owns_address?(tenant_id, email_address, access_token)
      tenant_id == PERSONAL_ACCOUNTS_TENANT_ID || verified_domains(tenant_id, access_token).include?(email_address.split("@").last.downcase)
    end

    def verified_domains(tenant_id, access_token)
      organization = Array(graph("organization", access_token, "$select" => "id,verifiedDomains")["value"]).find { it["id"] == tenant_id }
      Array(organization&.dig("verifiedDomains")).map { it["name"].to_s.downcase }
    end

    def graph(path, access_token, params = nil)
      JSON.parse(Integration::Microsoft.http(GRAPH).get(path, params, "Authorization" => "Bearer #{access_token}").body)
    end
end
