class FileText
  class Unreadable < StandardError; end
  class Busy < Unreadable; end

  WORD = "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
  EXCEL = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"
  POWERPOINT = "application/vnd.openxmlformats-officedocument.presentationml.presentation"
  TEXT_TYPES = %w[ text/plain text/csv text/markdown application/json ].freeze

  def self.utf8(bytes)
    text = bytes.dup.force_encoding(Encoding::UTF_8)
    text if text.valid_encoding?
  end

  def initialize(bytes, content_type)
    @bytes, @content_type = bytes, content_type
  end

  def to_s
    @text ||= read.to_s.scrub
  end

  private
    def read
      case @content_type
      when "application/pdf" then pdf
      when WORD, EXCEL, POWERPOINT then office
      when *TEXT_TYPES then self.class.utf8(@bytes)
      when "text/html" then html
      end
    end

    def html
      document = Nokogiri::HTML5(self.class.utf8(@bytes).to_s)
      document.css("head, style, script").remove
      document.css("br").each { it.replace("\n") }
      document.css("p, div, li, tr, h1, h2, h3, h4, h5, h6, blockquote").each { it.add_next_sibling("\n") }
      document.text.gsub(/[ \t]+/, " ").gsub(/ *\n */, "\n").gsub(/\n{3,}/, "\n\n").strip
    end

    def pdf
      Pdf.new(@bytes).text
    end

    def office
      RubyLLM::FileStore::Converters::Office.call(RubyLLM::Attachment.new(StringIO.new(@bytes), filename: "file", mime_type: @content_type)) or raise Unreadable
    end
end
