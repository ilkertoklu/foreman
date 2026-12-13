module OfficeFilesTestHelper
  TEMPLATES = { word: "template.docx", excel: "template.xlsx", powerpoint: "template.pptx" }.freeze

  def office_bytes(kind)
    file_fixture(TEMPLATES.fetch(kind.to_sym)).binread
  end

  def office_upload(kind, filename: TEMPLATES.fetch(kind.to_sym), bytes: office_bytes(kind))
    Rack::Test::UploadedFile.new(StringIO.new(bytes), original_filename: filename)
  end

  def office_parts(bytes)
    Zip::File.open_buffer(StringIO.new(bytes)).entries.reject(&:directory?).to_h { [ it.name, it.get_input_stream.read.force_encoding(Encoding::UTF_8) ] }
  end

  def office_zip(parts)
    Zip::OutputStream.write_buffer { |zip| parts.each { |name, content| zip.put_next_entry(name); zip.write(content) } }.string
  end

  def set_content_type(parts, name, type)
    types = parts["[Content_Types].xml"].gsub(%r{<Override PartName="/#{Regexp.escape(name)}"[^>]*/>}, "")
    parts["[Content_Types].xml"] = types.sub("</Types>", %(<Override PartName="/#{name}" ContentType="#{type}"/></Types>))
  end

  def macro_word_bytes
    parts = office_parts(office_bytes(:word))
    parts["word/vbaProject.bin"] = "VBA"
    set_content_type parts, "word/document.xml", "application/vnd.ms-word.document.macroEnabled.main+xml"
    office_zip(parts)
  end
end
