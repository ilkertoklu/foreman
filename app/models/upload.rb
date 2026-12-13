class Upload
  MAX_FILES = 5
  MAX_BYTES = 20.megabytes

  TYPES = {
    "application/pdf" => ".pdf",
    "image/png" => ".png",
    "image/jpeg" => ".jpg",
    "image/webp" => ".webp",
    "image/gif" => ".gif",
    "text/plain" => ".txt",
    "text/csv" => ".csv",
    "text/markdown" => ".md",
    "application/json" => ".json",
    "application/vnd.openxmlformats-officedocument.wordprocessingml.document" => ".docx",
    "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" => ".xlsx",
    "application/vnd.ms-excel" => ".xls",
    "application/vnd.openxmlformats-officedocument.presentationml.presentation" => ".pptx"
  }.freeze

  ACCEPT = (TYPES.values + %w[ .jpeg ]).join(",")

  IMAGE_EDGE = 2_576
  IMAGE_BYTES = 5.megabytes
  IMAGE_PIXELS = 200_000_000
  IMAGE_COPY = { format: "webp", quality: 85 }.freeze
  UNSUPPORTED = "isn’t supported. Add a PDF, image, text, CSV, Word, Excel or PowerPoint file."

  attr_reader :files

  delegate :any?, to: :files

  def initialize(files)
    @files = Array(files).select { stored_or_uploaded?(it) }
  end

  def blobs
    files.map do |file|
      blob = if file.is_a?(ActiveStorage::Blob)
        file
      else
        ActiveStorage::Blob.create_and_upload!(io: file.tempfile, filename: filename(file), content_type: content_type(file))
      end
      image_copy(blob) || blob
    end
  end

  def error
    if files.size > MAX_FILES
      "You can add up to #{MAX_FILES} files."
    elsif files.sum { byte_size(it) } > MAX_FILES * MAX_BYTES
      "All files together can be up to #{MAX_FILES * MAX_BYTES / 1.megabyte} MB."
    elsif (big = files.find { byte_size(it) > MAX_BYTES })
      "#{filename(big)} is too big. Each file can be up to #{MAX_BYTES / 1.megabyte} MB."
    elsif (odd = files.find { !TYPES.key?(content_type(it)) })
      "#{filename(odd)} #{UNSUPPORTED}"
    end
  end

  private
    def stored_or_uploaded?(file)
      file.is_a?(ActiveStorage::Blob) || file.respond_to?(:tempfile)
    end

    def content_type(file)
      bytes = file.respond_to?(:tempfile) ? file.tempfile.read : file.download
      type = Marcel::MimeType.for(StringIO.new(bytes))

      if type.in?(%w[ application/octet-stream text/plain ])
        text_type_by_name(file) if FileText.utf8(bytes)
      elsif type == "application/x-ole-storage"
        "application/vnd.ms-excel" if File.extname(filename(file)).casecmp?(".xls")
      else
        type
      end
    ensure
      file.tempfile.rewind if file.respond_to?(:tempfile)
    end

    def text_type_by_name(file)
      Marcel::MimeType.for(name: filename(file)).presence_in(FileText::TEXT_TYPES)
    end

    def image_copy(blob)
      return unless blob.content_type.in?(%w[ image/png image/jpeg image/webp image/gif ])

      bytes = blob.download
      width, height = ImageFile.new(bytes).size
      if width && width * height <= IMAGE_PIXELS && ([ width, height ].max > IMAGE_EDGE || bytes.bytesize > IMAGE_BYTES || blob.content_type == "image/gif")
        copy = ImageFile.new(bytes).copy(width: IMAGE_EDGE, height: IMAGE_EDGE, **IMAGE_COPY)
        ActiveStorage::Blob.create_and_upload!(io: StringIO.new(copy), filename: "#{blob.filename.base}.webp", content_type: "image/webp")
          .tap { blob.purge }
      end
    rescue ImageFile::Unreadable
      nil
    end

    def byte_size(file)
      file.respond_to?(:byte_size) ? file.byte_size : file.size
    end

    def filename(file)
      (file.respond_to?(:original_filename) ? file.original_filename : file.filename).to_s
    end
end
