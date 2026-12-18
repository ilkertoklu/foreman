class ConnectionServer < RubyLLM::MCP
  class Unreachable < RubyLLM::ConnectionError; end
  class Refused < RubyLLM::MCP::Error
    attr_reader :connection

    def initialize(message = nil, connection: nil, **)
      @connection = connection
      super(message, **)
    end
  end

  inputs :connection, :chat
  timeout Integration::CALL_TIMEOUT.to_i

  requires_approval if: ->(tool) { asks_approval_for?(tool) }

  rescue_from(Unreachable) { |error| { error: error.message } }

  def tools
    tools = reach { super }
    connection.remember_tool_titles server_tools.to_h { [ it["name"], Integration.server_title(it) ] }.compact
    chat.nil? || chat.offers_changes? ? tools : tools.select(&:read_only?)
  end

  def run(tool, arguments, **options)
    carry_out(tool, arguments) { super(tool, it, **options) }
  end

  def asks_approval_for?(tool)
    chat ? chat.asks_approval_for?(connection, tool) : !tool.read_only?
  end

  def carry_out(tool, arguments)
    arguments = chat.with_approved_edits(arguments) if chat

    if chat&.rehearsal? && !tool.read_only?
      "REHEARSAL: this change wasn’t made. In a real run, #{tool.name} would have run with this input:\n#{JSON.pretty_generate(arguments)}"
    else
      result = reach { yield arguments }
      chat ? chat.with_approval_noted(result) : result
    end
  end

  def declares_destructive?(tool)
    annotations = server_tool(tool.server_name)&.dig("annotations")
    annotations.is_a?(Hash) && annotations["destructiveHint"] == true
  end

  def authorization_headers(verb)
    request_headers(verb)
  end

  private
    def reach
      ensure_still_public
      yield
    rescue RubyLLM::UnauthorizedError, RubyLLM::ForbiddenError => error
      raise Refused.new("#{connection.display_name} didn’t accept the connection’s access", connection: connection, response: error.response)
    end

    def ensure_still_public
      raise Unreachable, "#{connection.display_name}’s address no longer points to a public server" unless connection.public_url?
    end
end
