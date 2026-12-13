class Whatsapp::Text
  LIMIT = 4096
  MAX_MESSAGES = 3

  def initialize(markdown)
    @text = whatsapp(markdown.to_s.strip)
  end

  def messages(ending: nil)
    messages = parts.first(MAX_MESSAGES)
    return Array(ending) if messages.empty?

    if ending
      room = LIMIT - ending.length - 2
      messages[-1] = "#{messages.last.first(room - 1)}…" if messages.last.length > room
      messages[-1] += "\n\n#{ending}"
    end
    messages
  end

  def cut?
    parts.size > MAX_MESSAGES
  end

  private
    def whatsapp(text)
      text
        .gsub(/(?<![*\w])\*(?![\s*])([^*\n]+?)(?<!\s)\*(?![*\w])/, '_\1_')
        .gsub(/\*\*(.+?)\*\*|__(.+?)__/) { "*#{$1 || $2}*" }
        .gsub(/^\#{1,6}\s+(.+)$/) { "*#{$1.delete("*")}*" }
        .gsub(/!?\[([^\]]+)\]\((\S+?)\)/) { $1 == $2 ? $2 : "#{$1} (#{$2})" }
        .gsub(/^\s*[-*_]{3,}\s*$/, "")
        .gsub(/\n{3,}/, "\n\n")
    end

    def parts
      @parts ||= @text.split(/(?<=\n\n)/).flat_map { it.length > LIMIT ? it.scan(/.{1,#{LIMIT}}/m) : it }
        .each_with_object([ +"" ]) { |piece, parts| parts.last.length + piece.length > LIMIT ? parts << piece.dup : parts.last << piece }
        .map(&:strip).compact_blank
    end
end
