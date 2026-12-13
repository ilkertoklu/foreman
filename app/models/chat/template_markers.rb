class Chat::TemplateMarkers
  CHAT_TEMPLATE_PROVIDERS = %w[ hetzner ]

  def self.escape(payload, model:)
    new(payload).escape if model.provider.in?(CHAT_TEMPLATE_PROVIDERS)
  end

  def initialize(payload)
    @payload = payload
  end

  def escape
    @payload[:messages] = texts(@payload[:messages])
    @payload[:tools] &&= descriptions(@payload[:tools])
  end

  private
    def texts(value)
      case value
      when String then DataBlock.escape_template_markers(value)
      when Array then value.map { texts(it) }
      when Hash then value.to_h { |key, item| [ key, key.to_s == "tool_calls" ? item : texts(item) ] }
      else value
      end
    end

    def descriptions(value)
      case value
      when Array then value.map { descriptions(it) }
      when Hash then value.to_h { |key, item| [ key, key.to_s == "description" && item.is_a?(String) ? DataBlock.escape_template_markers(item) : descriptions(item) ] }
      else value
      end
    end
end
