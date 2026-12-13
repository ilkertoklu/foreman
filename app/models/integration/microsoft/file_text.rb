class Integration::Microsoft::FileText
  TEXT_EXTENSIONS = %w[ txt csv md json xml ].freeze

  def self.readable?(name)
    extension(name).in?(TEXT_EXTENSIONS + %w[ html htm docx pptx xlsx pdf ])
  end

  def self.extension(name)
    File.extname(name.to_s).delete_prefix(".").downcase
  end

  def initialize(name, bytes)
    @name, @bytes = name, bytes
  end

  def content
    case self.class.extension(@name)
    when "pdf" then RubyLLM::Attachment.new(StringIO.new(@bytes), filename: @name, mime_type: "application/pdf")
    when *TEXT_EXTENSIONS then ::FileText.utf8(@bytes).to_s
    else ::FileText.new(@bytes, Marcel::MimeType.for(name: @name)).to_s
    end
  rescue ::FileText::Unreadable
    raise Integration::Microsoft::Error, "#{@name} couldn’t be read; the file may be damaged or password-protected"
  end
end
