class Integration::Microsoft::ChatMessageText
  CARD = %r{\Aapplication/vnd\.microsoft\.(teams\.)?card\.}
  MAX_CARD_CHARACTERS = 10_000
  TEXT_FIELDS = %w[ title subtitle summary text activityTitle activitySubtitle activityText ].freeze
  ACTION_FIELDS = %w[ actions buttons potentialAction tap selectAction inlineAction fallback msteams ].freeze

  def initialize(message)
    @message = message
  end

  def to_s
    [ body, *cards ].compact_blank.join("\n\n")
  end

  private
    def body
      content = @message.dig("body", "content").to_s
      @message.dig("body", "contentType") == "html" ? ::FileText.new(content, "text/html").to_s : content.strip
    end

    def cards
      @message["attachments"].to_a.filter_map do |attachment|
        next unless attachment["contentType"].to_s.match?(CARD)

        lines(JSON.parse(attachment["content"].to_s)).compact_blank.join("\n").truncate(MAX_CARD_CHARACTERS, omission: "\n[The rest of the card was left out.]").presence
      rescue JSON::ParserError
        nil
      end
    end

    def lines(node)
      case node
      when Array then node.flat_map { lines(it) }
      when Hash then node.except(*ACTION_FIELDS).flat_map { |field, value| field == "facts" ? facts(value) : text(field, value) }
      else []
      end
    end

    def text(field, value)
      if value.is_a?(String)
        field.in?(TEXT_FIELDS) ? [ value.strip ] : []
      else
        lines(value)
      end
    end

    def facts(list)
      Array(list).grep(Hash).map do |fact|
        label = fact.values_at("title", "name", "key").compact.first.to_s.delete_suffix(":")
        [ label, fact["value"] ].compact_blank.join(": ")
      end
    end
end
