module MarkdownHelper
  MARKDOWN_OPTIONS = {
    extension: { table: true, strikethrough: true, autolink: true, tasklist: true, shortcodes: true },
    render: { hardbreaks: true, escaped_char_spans: true }
  }.freeze
  MARKDOWN_TAGS = %w[ p br strong em del code pre blockquote ul ol li h1 h2 h3 h4 h5 h6 hr a table thead tbody tr th td ].freeze
  WEB_LINK = %r{\A(https?://|mailto:)}i
  FIRST_ANSWER_HEADING = 2

  def markdown(text, disclosure: Message::Disclosure.everything)
    html = Commonmarker.to_html(text.to_s, options: MARKDOWN_OPTIONS)
    fragment = Nokogiri::HTML5.fragment(sanitize(html, tags: MARKDOWN_TAGS, attributes: %w[ href start ]))

    open_web_links_beside_the_chat_and_unlink_the_rest(fragment)
    start_headings_under_the_page_title(fragment)
    disclosure.apply(fragment).to_html.html_safe
  end

  def streaming_markdown(text, disclosure: Message::Disclosure.everything)
    markdown(close_markers_left_open(text.to_s), disclosure: disclosure)
  end

  private
    def open_web_links_beside_the_chat_and_unlink_the_rest(fragment)
      fragment.css("a").each do |link|
        if link["href"].to_s.match?(WEB_LINK)
          link["target"] = "_blank"
          link["rel"] = "noopener noreferrer"
        else
          link.replace(link.children)
        end
      end
    end

    def start_headings_under_the_page_title(fragment)
      headings = fragment.css("h1, h2, h3, h4, h5, h6")
      if (top = headings.map { it.name[1].to_i }.min)
        headings.each { it.name = "h#{(it.name[1].to_i + FIRST_ANSWER_HEADING - top).clamp(FIRST_ANSWER_HEADING, 6)}" }
      end
    end

    def close_markers_left_open(text)
      if text.scan(/^ {0,3}```/).size.odd?
        text + "\n```"
      else
        paragraph = text.split(/\n\s*\n/).last.to_s
        text += "`" if paragraph.gsub("```", "").count("`").odd?

        if paragraph.scan("**").size.odd?
          text.match?(/\*\*\s*\z/) ? text.sub(/\*\*\s*\z/, "") : text + "**"
        else
          text
        end
      end
    end
end
