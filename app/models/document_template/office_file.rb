class DocumentTemplate::OfficeFile
  MAIN_TYPES = {
    "application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml" => "word",
    "application/vnd.openxmlformats-officedocument.wordprocessingml.template.main+xml" => "word",
    "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml" => "excel",
    "application/vnd.openxmlformats-officedocument.spreadsheetml.template.main+xml" => "excel",
    "application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml" => "powerpoint",
    "application/vnd.openxmlformats-officedocument.presentationml.template.main+xml" => "powerpoint"
  }.freeze

  MACRO_EXTENSIONS = %w[ .docm .dotm .xlsm .xltm .xlam .pptm .potm .ppam .ppsm ].freeze
  MACRO_TYPES = /macroEnabled|vbaProject|vbaData/i
  EMBEDDED_TYPES = /activeX|oleObject|\/control\z/i
  HYPERLINK = "http://schemas.openxmlformats.org/officeDocument/2006/relationships/hyperlink"

  NOT_OFFICE = "isn’t a Word (.docx), Excel (.xlsx) or PowerPoint (.pptx) file."
  MACROS = "contains macros. Upload a .docx, .xlsx or .pptx without macros."
  EMBEDDED = "contains an ActiveX control or an embedded object. Remove them and upload it again."
  EXTERNAL = "has content linked to an outside address, like an attached template or a linked picture, " \
    "so the file reaches that address every time it opens. Remove the link and upload it again."

  attr_reader :filename

  def initialize(bytes, filename:)
    @bytes, @filename = bytes, filename.to_s
  end

  def kind
    inspect_package unless defined?(@kind)
    @kind
  end

  def error
    if @bytes.bytesize > DocumentTemplate::MAX_BYTES
      "#{filename} is too large. The limit is #{DocumentTemplate::MAX_BYTES / 1.megabyte} MB."
    elsif File.extname(filename).downcase.in?(MACRO_EXTENSIONS)
      "#{filename} #{MACROS}"
    else
      inspect_package unless defined?(@kind)
      @error
    end
  end

  private
    def inspect_package
      @kind = nil
      package = DocumentTemplate::Package.read(@bytes)
      relationships = package.parts.keys.select { it.end_with?(".rels") }.flat_map { package.xml(it).root.element_children }
      types = package.content_types.root.element_children.filter_map { it["ContentType"] } + relationships.filter_map { it["Type"] }

      if package.parts.keys.any? { File.basename(it).casecmp?("vbaProject.bin") } || types.any? { it.match?(MACRO_TYPES) }
        @error = "#{filename} #{MACROS}"
      elsif types.any? { it.match?(EMBEDDED_TYPES) }
        @error = "#{filename} #{EMBEDDED}"
      elsif relationships.any? { reaches_out_when_opened?(it) }
        @error = "#{filename} #{EXTERNAL}"
      elsif (@kind = MAIN_TYPES[package.content_type(package.main_part)]).nil?
        @error = "#{filename} #{NOT_OFFICE}"
      end
    rescue DocumentTemplate::Package::TooLarge => error
      @kind, @error = nil, "#{filename} is too large: #{error.message}."
    rescue DocumentTemplate::Package::Unreadable
      @kind, @error = nil, "#{filename} #{NOT_OFFICE}"
    end

    def reaches_out_when_opened?(relationship)
      relationship["TargetMode"] == "External" && relationship["Type"] != HYPERLINK
    end
end
