class DocumentTemplate::Package
  class Unreadable < StandardError; end
  class TooLarge < Unreadable; end

  MAX_PARTS = 2_000
  MAX_UNPACKED_BYTES = 100.megabytes
  MAX_XML_BYTES = 20.megabytes
  CONTENT_TYPES = "[Content_Types].xml"
  OFFICE_DOCUMENT = "http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument"

  attr_reader :parts

  def self.read(bytes)
    io = StringIO.new(bytes)
    raise Unreadable, "too many parts" if Zip::File.count_entries(io) > MAX_PARTS

    zip = Zip::File.open_buffer(io)
    raise too_large(MAX_UNPACKED_BYTES) if zip.entries.sum(&:size) > MAX_UNPACKED_BYTES

    budget = MAX_UNPACKED_BYTES
    new(zip.entries.reject(&:directory?).to_h do |entry|
      raise Unreadable, "invalid part name" unless clean_name?(entry.name)

      content = entry.get_input_stream { it.read(budget + 1) }.to_s
      budget -= content.bytesize
      raise too_large(MAX_UNPACKED_BYTES) if budget.negative?

      [ entry.name, text_or_binary(entry.name, content) ]
    end)
  rescue Zip::Error, Errno::ENOENT, ArgumentError => error
    raise Unreadable, error.message
  end

  def self.too_large(limit)
    TooLarge.new("it unpacks to more than #{ActiveSupport::NumberHelper.number_to_human_size(limit)}")
  end

  def self.clean_name?(name)
    !name.start_with?("/") && name.split("/").none? { it.in?(%w[ . .. ]) } && !name.include?("\\")
  end

  def self.text_or_binary(name, bytes)
    name.end_with?(".xml", ".rels") ? bytes.force_encoding(Encoding::UTF_8) : bytes
  end

  def initialize(parts = {})
    @parts = parts
  end

  def xml(name)
    content = parts.fetch(name)
    raise self.class.too_large(MAX_XML_BYTES) if content.bytesize > MAX_XML_BYTES

    Nokogiri::XML(content) { it.strict.nonet }.tap do |document|
      raise Unreadable, "contains a DTD" if document.internal_subset
    end
  rescue KeyError, Nokogiri::XML::SyntaxError => error
    raise Unreadable, error.message
  end

  def content_types
    @content_types ||= xml(CONTENT_TYPES)
  end

  def content_type(name)
    override = content_types.root.element_children.find { it.name == "Override" && it["PartName"] == "/#{name}" }
    override&.[]("ContentType") || content_types.root.element_children.find { it.name == "Default" && it["Extension"].casecmp?(File.extname(name).delete(".")) }&.[]("ContentType")
  end

  def main_part
    target = relationships("").find { it[:type] == OFFICE_DOCUMENT }&.dig(:target)
    target or raise Unreadable, "no main document"
  end

  def relationships(name)
    return [] unless parts.key?(relationships_name(name))

    xml(relationships_name(name)).root.element_children.map do |relationship|
      { id: relationship["Id"], type: relationship["Type"], external: relationship["TargetMode"] == "External",
        target: relationship["TargetMode"] == "External" ? relationship["Target"] : resolve(name, relationship["Target"]) }
    end
  end

  private
    def relationships_name(name)
      directory, base = File.split(name)
      directory == "." ? "_rels/#{base}.rels" : "#{directory}/_rels/#{base}.rels"
    end

    def resolve(name, target)
      path = target.start_with?("/") ? target.delete_prefix("/") : File.join(File.dirname(name), target)
      Pathname.new(path).cleanpath.to_s.delete_prefix("./")
    end
end
