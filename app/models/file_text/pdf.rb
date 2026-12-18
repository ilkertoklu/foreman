class FileText::Pdf
  CPU_TIME = 20.seconds
  TIMEOUT = CPU_TIME * 4
  MEMORY = 512.megabytes
  OUTPUT_BYTES = 64.megabytes
  KEPT_FOR = 1.day

  SCRIPT = <<~RUBY
    require "json"
    require "pdf-reader"
    input = File.binread(ARGV.shift)
    $stdout.sync = true
    puts "ready"
    reader = PDF::Reader.new(StringIO.new(input))
    pages = begin
      reader.objects.page_references.size
    rescue StandardError
      0
    end
    puts [ reader.page_count, pages ].max
    limit = Integer(ARGV.first) if ARGV.first
    read = 0
    reader.pages.each do |page|
      break if limit && read >= limit
      text = page.text.scrub
      read += text.length
      puts JSON.generate(text)
    end
  RUBY

  def self.call(attachment)
    new(attachment.content.to_s.b).text.presence
  rescue FileText::Unreadable
    nil
  end

  def initialize(bytes)
    @bytes = bytes
  end

  def text
    raise FileText::Unreadable if Rails.cache.read(key) == false

    read.second.join("\n\n")
  end

  def pages
    pages = Rails.cache.read(key)
    raise FileText::Unreadable if pages == false

    pages || read(0).first
  end

  private
    def read(*arguments)
      (_ready, pages, *texts), failure = ParserSandbox.new(cpu_time: CPU_TIME, memory: MEMORY, timeout: TIMEOUT, output_bytes: OUTPUT_BYTES)
        .read(SCRIPT, @bytes, *arguments)
      Rails.logger.warn "PDF not read: #{failure}" if failure

      pages = (pages.to_i if pages&.match?(/\A[1-9]\d*\z/))
      Rails.cache.write(key, pages || false, expires_in: KEPT_FOR) if pages || !failure&.machine?
      raise FileText::Busy if failure&.machine?
      raise FileText::Unreadable if pages.nil? || failure

      [ pages, texts.map { JSON.parse(it.force_encoding(Encoding::UTF_8)) } ]
    end

    def key
      @key ||= [ "file_text/pdf", Digest::SHA256.hexdigest(@bytes) ]
    end
end
