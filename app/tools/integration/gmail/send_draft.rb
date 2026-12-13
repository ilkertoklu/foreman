class Integration::Gmail::SendDraft < RubyLLM::Tool
  class Refused < StandardError; end

  API = "https://gmail.googleapis.com/gmail/v1/users/me/"

  description "Sends a draft prepared in Gmail. A sent email can't be taken back. Write the draft's recipients and subject " \
    "exactly as you read them: the person sees them when approving, and the email isn't sent if they don't match the draft."

  parameter :draft_id, description: "The draft's ID (draft id)"
  parameter :to, description: "All of the draft's recipients (To, Cc and Bcc), separated by commas"
  parameter :subject, description: "The draft's subject"

  rescue_from(Refused) { |error| { error: error.message } }

  def initialize(mcp)
    @mcp = mcp
  end

  def name
    "#{connection.tool_prefix}_send_draft"
  end

  def requires_approval?(_tool_call = nil)
    !rehearsal?
  end

  def read_only? = false
  def destructive? = true

  def execute(draft_id:, to:, subject:)
    return "REHEARSAL: no email was sent. In a real run, the draft “#{subject}” would have gone to #{to}." if rehearsal?

    if draft_matches?(draft_id, to:, subject:)
      request :post, "drafts/send", id: draft_id
      @mcp.chat ? @mcp.chat.with_approval_noted("Email sent.") : "Email sent."
    else
      raise Refused, "The draft's recipients or subject don't match what you wrote. Read the draft and write them exactly. The email was not sent."
    end
  end

  private
    def connection
      @mcp.connection
    end

    def rehearsal?
      @mcp.chat&.rehearsal?
    end

    def draft_matches?(draft_id, to:, subject:)
      draft = request(:get, "drafts/#{ERB::Util.url_encode(draft_id)}", format: "metadata", metadataHeaders: %w[ To Cc Bcc Subject ])
      headers = Array(draft.dig("message", "payload", "headers")).to_h { [ it["name"].downcase, it["value"].to_s ] }
      addresses = headers.values_at("to", "cc", "bcc").compact.flat_map { addresses_in(it) }

      addresses.sort == addresses_in(to).sort && headers["subject"].to_s.squish == subject.to_s.squish
    end

    def addresses_in(text)
      text.to_s.scan(/[^\s<>,;"]+@[^\s<>,;"]+/).map(&:downcase)
    end

    def request(verb, path, params = {})
      http = Upstream.http(API, timeout: Integration::CALL_TIMEOUT)
      response = if verb == :get
        http.get(path, params, @mcp.authorization_headers("GET"))
      else
        http.post(path, params.to_json, @mcp.authorization_headers("POST").merge("Content-Type" => "application/json"))
      end

      case response.status
      when 200..299 then JSON.parse(response.body.presence || "{}")
      when 403 then raise Refused, "This Gmail connection isn't allowed to send. Reconnect Gmail on the Connections page. The draft is still in Gmail."
      when 404 then raise Refused, "Couldn't find the draft. It may have been sent or deleted."
      else raise Refused, "Gmail refused the request (HTTP #{response.status}). The email was not sent."
      end
    rescue Faraday::Error, JSON::ParserError
      raise Refused, "Couldn't reach Gmail. The email was not sent."
    end
end
