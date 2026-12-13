class Integration::Microsoft::Tool < RubyLLM::Tool
  RESULTS = 10

  rescue_from StandardError, with: :report_failure
  rescue_from(Integration::Microsoft::Error, ConnectionServer::Unreachable) { |error| { error: error.message } }

  def self.tool_name
    name.demodulize.underscore
  end

  def initialize(mcp)
    @mcp = mcp
  end

  def name
    "#{@mcp.connection.tool_prefix}_#{self.class.tool_name}"
  end

  def read_only? = false
  def destructive? = false

  def requires_approval?(_tool_call = nil)
    @mcp.asks_approval_for?(self)
  end

  def call(tool_call: nil, **arguments)
    @mcp.carry_out(self, arguments) { super(tool_call: tool_call, **it) }
  end

  private
    def graph
      @graph ||= Integration::Microsoft::Graph.new(@mcp.connection.authorization)
    end

    def refuse(reason)
      raise Integration::Microsoft::Error, reason
    end

    def report_failure(error)
      Rails.error.report(error)
      { error: "The tool ran into an unexpected error." }
    end

    def person(recipient)
      address = recipient.to_h["emailAddress"].to_h
      [ address["name"], ("<#{address["address"]}>" if address["address"]) ].compact.join(" ").presence || "unknown"
    end

    def people(recipients)
      Array(recipients).map { person(it) }.join(", ")
    end

    def recipients(addresses)
      addresses.to_s.split(/[,;]/).map(&:strip).compact_blank.map { { emailAddress: { address: it } } }
    end

    def time(value)
      value = Time.zone.parse(value) if value.is_a?(String)
      value&.in_time_zone&.strftime("%Y-%m-%d %H:%M")
    end

    def quantity(count, noun)
      "#{count} #{noun.pluralize(count)}"
    end

    def day(value)
      value.strftime("%Y-%m-%d")
    end

    def escape(id)
      ERB::Util.url_encode(id.to_s)
    end

    def strip_tags(html)
      ::FileText.new(html.to_s, "text/html").to_s.squish
    end
end
