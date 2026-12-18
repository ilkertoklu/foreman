class ImageFile
  class Unreadable < StandardError; end

  CPU_TIME = 15.seconds
  TIMEOUT = CPU_TIME * 4
  MEMORY = 512.megabytes
  HELD = MEMORY / 2
  SCANS = 100
  OUTPUT_BYTES = 16.megabytes
  KEPT_FOR = 1.day
  SLOT_WAIT = 30.seconds

  mattr_accessor :slots, default: ImageFile::Slots.new(Integer(ENV.fetch("IMAGE_SLOTS", 2)), directory: Rails.root.join("tmp/image_file", Rails.env))

  SCRIPT = <<~'RUBY'
    require "vips"
    formats_a_model_is_sent = %w[ VipsForeignLoadJpeg VipsForeignLoadPng VipsForeignLoadWebp VipsForeignLoadNsgif ]
    Vips.block_untrusted(true)
    Vips.block("VipsForeignLoad", true)
    formats_a_model_is_sent.each { Vips.block(it, false) }
    Vips.concurrency_set(1)
    Vips.cache_set_max(0)
    input = File.binread(ARGV.shift)
    mode, limit, most_scans, width, height, format, quality = ARGV
    $stdout.sync = true
    puts "ready"

    image = Vips::Image.new_from_buffer(input, "")
    fields = image.get_fields
    field = ->(name) { image.get(name) if fields.include?(name) }
    pixels = image.width * image.height
    scans = 0
    held = case field.("vips-loader")
    when /\Apngload/ then field.("interlaced").to_i.positive? ? pixels * image.bands * (image.format == :ushort ? 2 : 1) : 0
    when /\Ajpegload/
      start_of_scan = "\xFF\xDA".b
      at = -2
      scans += 1 while scans <= Integer(most_scans) && (at = input.index(start_of_scan, at + 2))
      field.("interlaced").to_i.positive? ? pixels * image.bands * 2 : 0
    when /\Agifload/ then pixels * 4
    when /\Awebpload/
      image_chunks, most_chunks_before_the_image = [ "VP8 ", "VP8L", "ANIM" ], 64
      chunks, offset = [], 12
      until offset + 8 > input.bytesize || chunks.size == most_chunks_before_the_image || image_chunks.include?(chunks.last)
        name, size = input.unpack("a4V", offset: offset)
        chunks << name
        offset += 8 + size + size % 2
      end
      chunks.last == "VP8 " && !chunks.include?("ALPH") ? 0 : pixels * 4
    else exit 1
    end
    turned = field.("orientation").to_i.between?(5, 8)
    puts [ *(turned ? [ image.height, image.width ] : [ image.width, image.height ]), held, scans ].join(" ")

    if mode == "copy" && held <= Integer(limit) && scans <= Integer(most_scans)
      copy = Vips::Image.thumbnail_buffer(input, Integer(width), height: Integer(height), size: :down)
      mild_sharpening_like_image_processing = Vips::Image.new_from_array([ [ -1, -1, -1 ], [ -1, 32, -1 ], [ -1, -1, -1 ] ], 24)
      copy = copy.conv(mild_sharpening_like_image_processing, precision: :integer)
      options = { strip: true }
      options[:Q] = Integer(quality) if quality
      puts [ copy.write_to_buffer(".#{format}", **options) ].pack("m0")
    end
  RUBY

  def initialize(file)
    @file = file
  end

  def size
    opened = Rails.cache.read(key)
    opened = read("size").first if opened.nil?
    opened || nil
  rescue Unreadable
    nil
  end

  def copy(width:, height:, format:, quality: nil)
    raise Unreadable if Rails.cache.read(key) == false

    read("copy", width, height, format, *quality).second
  end

  private
    def read(mode, *arguments)
      (_ready, header, copy), failure = run(mode, HELD, SCANS, *arguments)
      Rails.logger.warn "Image not read: #{failure}" if failure
      raise Unreadable if failure&.machine?

      size = opened(header) unless failure
      if size && mode == "copy" && (copy = decoded(copy)).nil?
        Rails.logger.warn "Image not read: it made no copy"
        size = nil
      end
      Rails.cache.write(key, size || false, expires_in: KEPT_FOR)
      raise Unreadable unless size

      [ size, copy ]
    end

    def run(*arguments)
      slots.hold(wait: SLOT_WAIT) do
        ParserSandbox.new(cpu_time: CPU_TIME, memory: MEMORY, timeout: TIMEOUT, output_bytes: OUTPUT_BYTES).read(SCRIPT, @file, *arguments)
      end || [ [], ParserSandbox::Failure.new(reason: "no slot came free in #{SLOT_WAIT.to_i} s", machine: true) ]
    end

    def opened(header)
      width, height, held, scans = header.to_s.match(/\A([1-9]\d*) ([1-9]\d*) (\d+) (\d+)\z/)&.captures&.map(&:to_i)

      if held && held > HELD
        Rails.logger.warn "Image not read: it would hold #{held / 1.megabyte} MB while it's read"
        nil
      elsif scans && scans > SCANS
        Rails.logger.warn "Image not read: it has over #{SCANS} scans"
        nil
      elsif held
        [ width, height ]
      end
    end

    def decoded(copy)
      copy&.unpack1("m0")
    rescue ArgumentError
      nil
    end

    def key
      @key ||= [ "image_file", @file.respond_to?(:path) ? Digest::SHA256.file(@file.path).hexdigest : Digest::SHA256.hexdigest(@file) ]
    end
end
