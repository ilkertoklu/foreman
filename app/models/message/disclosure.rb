class Message::Disclosure
  attr_reader :note

  def self.everything
    new(allowed: nil)
  end

  def self.nothing
    new(allowed: [])
  end

  def initialize(allowed:, note: Message::HIDDEN_LINK)
    @allowed = allowed&.to_set { key(it) }
    @note = note
  end

  def apply(fragment)
    unless everything?
      fragment.css("a").each { it.replace(it.children) unless allows?(it["href"]) }
      fragment.xpath(".//text()").each { it.content = withhold_addresses(it.content) }
    end
    fragment
  end

  def text(text)
    return text.to_s if everything?

    plain = text.to_s.gsub(/\S+/) { (word = unescape(it)).match?(Message::ADDRESS_PATTERN) ? word : it }
    withhold_addresses plain.gsub(/\[([^\]\n]{1,200})\]\(<?(#{Message::ADDRESS_PATTERN})>?\)/) { allows?($2) ? $& : $1 }
  end

  private
    def everything?
      @allowed.nil?
    end

    def allows?(address)
      everything? || @allowed.include?(key(address))
    end

    def withhold_addresses(text)
      text.gsub(Message::ADDRESS_PATTERN) { allows?($&) ? $& : note }
    end

    def key(address)
      address.to_s.strip.b.gsub(/%\h\h/) { it[1..].hex.chr }.force_encoding(Encoding::UTF_8).scrub.sub(%r{\A[a-z][a-z0-9+.-]*:(//)?}i, "").sub(%r{\A[^/?#]*}, &:downcase).chomp("/")
    end

    def unescape(word)
      word = word.gsub(/\\([[:punct:]])/, '\1')
      word.include?("&") ? Nokogiri::HTML5.fragment(word.gsub("<", "&lt;")).text : word
    end
end
