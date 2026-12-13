class Integration::Microsoft::Authorization
  class ConsentRequired < Integration::Microsoft::Error; end

  WORK_AND_SCHOOL_ACCOUNTS = "https://login.microsoftonline.com/organizations/oauth2/v2.0/"
  SELF_CONSENTED_SCOPES = %w[
    offline_access User.Read Mail.ReadWrite Mail.Send Calendars.ReadWrite Files.Read.All Sites.Read.All
    Chat.Read ChatMessage.Send Team.ReadBasic.All Channel.ReadBasic.All ChannelMessage.Send OnlineMeetings.Read
  ].freeze
  CHANNEL_MESSAGES = "https://graph.microsoft.com/ChannelMessage.Read.All"
  TRANSCRIPTS = "https://graph.microsoft.com/OnlineMeetingTranscript.Read.All"
  PENDING_FOR = 10.minutes
  REFRESH_EARLY = 1.minute

  def initialize(connection, client_id:, client_secret:)
    @connection, @client_id, @client_secret = connection, client_id, client_secret
  end

  def authorization_url(redirect_uri:)
    verifier, state = SecureRandom.urlsafe_base64(64), SecureRandom.urlsafe_base64(32)
    write "pending" => { "state" => state, "verifier" => verifier, "redirect_uri" => redirect_uri, "expires_at" => PENDING_FOR.from_now.to_i }

    query = {
      client_id: @client_id, response_type: "code", response_mode: "query", redirect_uri: redirect_uri, scope: SELF_CONSENTED_SCOPES.join(" "), state: state,
      code_challenge: Base64.urlsafe_encode64(Digest::SHA256.digest(verifier), padding: false), code_challenge_method: "S256", prompt: "select_account"
    }
    "#{WORK_AND_SCHOOL_ACCOUNTS}authorize?#{query.to_query}"
  end

  def authorize(params)
    pending = data["pending"] or raise Integration::Microsoft::Error, "Authorization hasn’t started"
    raise Integration::Microsoft::Error, "The authorization expired; try again" if pending["expires_at"] < Time.now.to_i
    raise Integration::Microsoft::Error, "The authorization request didn’t match" unless ActiveSupport::SecurityUtils.secure_compare(params["state"].to_s, pending["state"])

    tokens = request_tokens(grant_type: "authorization_code", code: params["code"], redirect_uri: pending["redirect_uri"], code_verifier: pending["verifier"])
    write "refresh_token" => tokens["refresh_token"], "tokens" => { "" => token_entry(tokens) }
  end

  def access_token(scope = nil)
    refresh(scope) if expiring?(scope)
    token(scope)["access_token"] or raise Integration::Microsoft::Error, "The Microsoft 365 connection isn’t authorized"
  end

  def refresh(scope = nil)
    @connection.reload
    if expiring?(scope)
      tokens = request_tokens(grant_type: "refresh_token", refresh_token: data["refresh_token"], scope: [ scope || SELF_CONSENTED_SCOPES, "offline_access" ].flatten.uniq.join(" "))

      @connection.with_lock do
        write data.merge("refresh_token" => tokens["refresh_token"] || data["refresh_token"], "tokens" => data["tokens"].to_h.merge(scope.to_s => token_entry(tokens)))
      end
    end
  end

  def expire(scope = nil)
    @connection.with_lock do
      write data.merge("tokens" => data["tokens"].to_h.merge(scope.to_s => token(scope).merge("expires_at" => 0)))
    end
  end

  def deauthorize
    write nil
  end

  private
    def data
      @connection.microsoft_credentials || {}
    end

    def write(data)
      @connection.update!(microsoft_credentials: data)
    end

    def token(scope)
      data.dig("tokens", scope.to_s) || {}
    end

    def expiring?(scope)
      token(scope)["expires_at"].to_i - REFRESH_EARLY.to_i < Time.now.to_i
    end

    def token_entry(tokens)
      { "access_token" => tokens["access_token"], "expires_at" => Time.now.to_i + tokens["expires_in"].to_i }
    end

    def request_tokens(**params)
      params = params.reverse_merge(scope: SELF_CONSENTED_SCOPES.join(" ")).merge(client_id: @client_id, client_secret: @client_secret)
      response = Integration::Microsoft.http(WORK_AND_SCHOOL_ACCOUNTS).post("token", params.to_query)
      body = JSON.parse(response.body)

      if response.success? && body["access_token"]
        body
      elsif body["suberror"] == "consent_required" || Array(body["error_codes"]).include?(65001)
        raise ConsentRequired, "Your company’s Microsoft 365 admin needs to give Foreman permission; reconnect once they have"
      else
        raise Integration::Microsoft::Error, "The Microsoft sign-in couldn’t be verified: #{body["error_description"].to_s.lines.first&.strip || response.status}"
      end
    rescue JSON::ParserError, Faraday::Error
      raise Integration::Microsoft::Error, "The Microsoft sign-in server couldn’t be reached"
    end
end
