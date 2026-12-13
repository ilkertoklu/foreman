class Agent::WatchedItems
  ID_FIELDS = %w[ id key identifier number url webUrl web_url link permalink htmlUrl html_url iid ].freeze
  TEXT_IDS = [ %r{https?://\S+}, /^\s*(?:id|post|channel|team):\s*(\S+)/i, /(?<![\w#])#?[A-Z][A-Z0-9]+-\d+\b/, /(?<![\w&])#\d+\b/ ].freeze
  TEXT_LIMIT = 10_000
  DEPTH = 4

  Item = Data.define(:key, :text)

  def initialize(result)
    @result = result
  end

  def to_a
    if (list = records)
      list.map { Item.new(key: record_key(it), text: JSON.pretty_generate(it).truncate(TEXT_LIMIT)) }
    else
      blocks.map { Item.new(key: text_key(it), text: it.truncate(TEXT_LIMIT)) }
    end.uniq(&:key)
  end

  private
    def records
      data = @result.try(:structured) || parse(text)
      list_in(data)
    end

    def parse(text)
      JSON.parse(text) if text.to_s.lstrip.start_with?("{", "[")
    rescue JSON::ParserError
      nil
    end

    def list_in(data, depth = 0)
      case data
      when Array then data if data.all?(Hash)
      when Hash
        lists = data.values.filter_map { list_in(it, depth + 1) if depth < DEPTH }
        lists.detect(&:any?) || lists.first
      end
    end

    def record_key(record)
      field = ID_FIELDS.detect { record[it].present? && !record[it].is_a?(Enumerable) }
      field ? "#{field}:#{record[field]}" : digest(record.to_json)
    end

    def blocks
      items = text.scan(/^[ \t]{0,3}(?:[-*•]|\d+[.)])[ \t]+.*(?:\n[ \t]{2,}\S.*)*/)
      items = text.split(/\n[ \t]*\n/) if items.empty?
      items.map(&:strip).compact_blank
    end

    def text
      @result.is_a?(String) ? @result : @result.text.to_s
    end

    def text_key(block)
      TEXT_IDS.lazy.filter_map { block[it] }.first&.then { "text:#{it.strip}" } || digest(block)
    end

    def digest(text)
      "sha:#{Digest::SHA256.hexdigest(text.squish)[0, 32]}"
    end
end
