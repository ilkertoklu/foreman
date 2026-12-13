class Chat::WebPageTool < RubyLLM::Tool
  class Refused < StandardError; end

  def self.tool_name = "read_web_page"

  MAX_BYTES = 5.megabytes
  MAX_REDIRECTS = 3
  TIMEOUT = 15.seconds
  READABLE = [ "text/html", "application/xhtml+xml", "application/pdf", *FileText::TEXT_TYPES ].freeze

  description "Reads a web page or an online PDF and returns its text. Use it whenever the person gives a link, " \
    "or a search result's page needs reading in full."

  parameter :url, description: "The address, starting with https://"

  rescue_from(Refused) { |error| { error: error.message } }
  rescue_from(FileText::Unreadable) { { error: "Couldn’t read the page; the file may be damaged or password-protected" } }
  rescue_from(FileText::Busy) { { error: "Couldn’t read the page right now; the page is fine, so try again in a moment" } }
  rescue_from(Faraday::Error, Timeout::Error) { { error: "Couldn’t fetch the page: the server didn’t respond" } }

  def execute(url:)
    response = fetch(url)
    "Source: [#{page_title(response) || url}](#{url})\n\n#{FileText.new(response.body, content_type(response))}"
  end

  private
    def fetch(url, redirects: 0)
      uri = URI.parse(url.to_s.strip)
      address = PublicAddress.for(uri.host) if uri.is_a?(URI::HTTPS)
      raise Refused, "Only public https:// addresses can be read" unless address

      response = Upstream.http(timeout: TIMEOUT, address: address)
        .get(uri, nil, "User-Agent" => "Foreman (+https://foreman.example)", "Accept" => READABLE.join(", "))

      if response.status.in?(300..399) && response.headers["location"].present?
        raise Refused, "The page redirects too many times" if redirects >= MAX_REDIRECTS
        fetch(uri.merge(response.headers["location"]).to_s, redirects: redirects + 1)
      elsif !response.success?
        raise Refused, "Couldn’t fetch the page: #{response.status}"
      elsif response.body.to_s.bytesize > MAX_BYTES
        raise Refused, "The page is too big to read"
      elsif READABLE.none? { response.headers["content-type"].to_s.start_with?(it) }
        raise Refused, "This address isn’t a readable page or PDF"
      else
        response
      end
    end

    def content_type(response)
      type = response.headers["content-type"].to_s.split(";").first.to_s.strip
      type.in?([ "text/html", "application/xhtml+xml", "" ]) ? "text/html" : type
    end

    def page_title(response)
      if content_type(response) == "text/html"
        Nokogiri::HTML5(FileText.utf8(response.body).to_s).at_css("title")&.text&.squish&.presence
      end
    end
end
