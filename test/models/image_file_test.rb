require "test_helper"
require "action_mailbox/test_helper"
require "vips"

class ImageFileTest < ActiveSupport::TestCase
  include RequestBodyTestHelper
  include ActionMailbox::TestHelper
  include ActiveJob::TestHelper

  READS_ANY_IMAGE = %($stdout.sync = true; puts "ready", "4 4 0 0", "")

  setup { @user = users(:amy_acme) }

  test "reads the size of the four kinds a model is sent, turned as the photo's EXIF says" do
    image = Vips::Image.black(40, 20)
    see_through = Vips::Image.black(40, 20, bands: 3).bandjoin(128).cast(:uchar)

    [ image.pngsave_buffer, image.jpegsave_buffer, image.jpegsave_buffer(interlace: true), image.webpsave_buffer, see_through.webpsave_buffer, image.gifsave_buffer ].each do |bytes|
      assert_equal [ 40, 20 ], ImageFile.new(bytes).size
    end
    turned = image.mutate { it.set_type!(GObject::GINT_TYPE, "orientation", 6) }.jpegsave_buffer
    assert_equal [ 20, 40 ], ImageFile.new(turned).size
  end

  test "opens no other kind, and nothing in the server's process opens an image at all" do
    tiff = Vips::Image.black(4, 4).tiffsave_buffer
    svg = %(<svg xmlns="http://www.w3.org/2000/svg" width="4" height="4"/>)

    [ tiff, svg, "2 2\n1 2\n3 4\n", file_fixture("refund.pdf").binread ].each { assert_nil ImageFile.new(it).size }
    assert_raises(Vips::Error) { Vips::Image.new_from_buffer(Vips::Image.black(4, 4).pngsave_buffer, "") }
    assert_equal [ ImageFile::Transformer, [], [] ], [ ActiveStorage.variant_transformer, ActiveStorage.analyzers, ActiveStorage.previewers ]
  end

  test "an image whose format would hold more than it may while read is refused from its header, and not tried again" do
    kinds = { webp: [ 14_000, 14_000 ], png: [ 14_000, 14_000 ], jpeg: [ 14_000, 14_000 ], gif: [ 10_000, 10_000 ], webp_behind_chunks: [ 14_000, 14_000 ], see_through_webp: [ 9_000, 9_000 ] }
    kinds.each do |kind, (width, height)|
      bomb = tiny_image_whose_header_claims(kind, width, height)

      assert_match "Image not read: it would hold", logged { assert_nil ImageFile.new(bomb).size, kind }, kind
      stub_const(ImageFile, :SCRIPT, READS_ANY_IMAGE) do
        assert_raises(ImageFile::Unreadable, kind.to_s) { ImageFile.new(bomb.dup).copy(width: 2_576, height: 2_576, format: :webp) }
      end
    end
  end

  test "a JPEG of more scans than an encoder writes is refused from its header: each scan reads the whole image again" do
    image = Vips::Image.black(8, 8, bands: 3).jpegsave_buffer(interlace: true)
    last_scan = image.byteslice(image.rindex("\xFF\xDA".b)...-2)
    scanned = ->(scans) { image.byteslice(0...-2) + last_scan * (scans - image.scan("\xFF\xDA".b).size) + "\xFF\xD9".b }

    assert_equal [ 8, 8 ], ImageFile.new(scanned.(ImageFile::SCANS)).size
    bomb = scanned.(ImageFile::SCANS + 1)
    assert_match "Image not read: it has over #{ImageFile::SCANS} scans", logged { assert_nil ImageFile.new(bomb).size }
    stub_const(ImageFile, :SCRIPT, READS_ANY_IMAGE) do
      assert_raises(ImageFile::Unreadable) { ImageFile.new(bomb.dup).copy(width: 2_576, height: 2_576, format: :webp) }
    end
  end

  test "an image that takes more memory than its header gave away is stopped, and not tried again" do
    bomb = tiny_image_whose_header_claims(:jpeg, 8_000, 8_000)

    log = logged do
      stub_const(ImageFile, :HELD, 1.terabyte) do
        stub_const(ImageFile, :MEMORY, 100.megabytes) do
          assert_raises(ImageFile::Unreadable) { ImageFile.new(bomb).copy(width: 2_576, height: 2_576, format: :webp) }
        end
      end
    end
    assert_match(/Image not read: it (took over 100 MB|stopped)/, log)
    assert_match "the file's doing", log
    stub_const(ImageFile, :SCRIPT, READS_ANY_IMAGE) { assert_nil ImageFile.new(bomb).size }
  end

  test "an image that keeps the reader working past its time is stopped and held against it; one the machine kept waiting isn't" do
    working, waiting = png, Vips::Image.black(20, 10).pngsave_buffer

    stub_const(ImageFile, :TOTAL, 1.second) do
      stub_const(Subprocess, :STARVED_SHARE_OF_A_STEP, 0.01) do
        stub_const(ImageFile, :SCRIPT, %($stdout.sync = true; puts "ready"; loop {})) { assert_nil ImageFile.new(working).size }
      end
      stub_const(Subprocess, :STARVED_SHARE_OF_A_STEP, 0.5) do
        stub_const(ImageFile, :SCRIPT, %($stdout.sync = true; puts "ready"; sleep)) { assert_nil ImageFile.new(waiting).size }
      end
    end

    assert_nil ImageFile.new(working).size
    assert_equal [ 20, 10 ], ImageFile.new(waiting).size
  end

  test "an image's reader stopped from outside, as the kernel does when it's short of memory, isn't held against the image" do
    log = logged do
      stub_const(ImageFile, :SCRIPT, %($stdout.sync = true; puts "ready"; Process.kill(:KILL, $$))) { assert_nil ImageFile.new(png).size }
    end

    assert_match "Image not read: it was stopped from outside (SIGKILL)", log
    assert_match "the machine's doing", log
    assert_equal [ 40, 20 ], ImageFile.new(png).size
  end

  test "the reader writes no file: libvips would put a large image on disk, where the memory watch doesn't look" do
    Dir.mktmpdir do |directory|
      written = File.join(directory, "disk")

      stub_const(ImageFile, :SCRIPT, %($stdout.sync = true; puts "ready"; File.write(#{written.inspect}, "x" * 1_000_000); puts "40 20 0 0")) do
        assert_nil ImageFile.new(png).size
      end
      assert_equal 0, File.size(written)
    end
  end

  test "an image waits for a slot, and one that got none in time isn't held against the file" do
    Dir.mktmpdir do |directory|
      slots, ImageFile.slots = ImageFile.slots, ImageFile::Slots.new(1, directory: directory)

      log = logged do
        ImageFile.slots.hold(wait: 0) do
          stub_const(ImageFile, :SLOT_WAIT, 0.3.seconds) { assert_nil ImageFile.new(png).size }
        end
      end
      assert_match "Image not read: no slot came free in 0 s; the machine's doing", log
      assert_equal [ 40, 20 ], ImageFile.new(png).size
    ensure
      ImageFile.slots = slots
    end
  end

  test "an image added to a chat is read by ImageFile as it's added, never by Active Storage, and a small one is kept as it came" do
    chat = start(:claude, files: [ Rack::Test::UploadedFile.new(StringIO.new(png), "image/png", original_filename: "screen.png") ])
    blob = chat.messages.questions.sole.attachments.sole.blob

    assert_enqueued_jobs 0, only: ActiveStorage::AnalyzeJob
    assert_equal [ "screen.png", png ], [ blob.filename.to_s, blob.download ]
    assert_equal [ 40, 20 ], Rails.cache.read([ "image_file", Digest::SHA256.hexdigest(png) ])
  end

  test "Active Storage makes no other variant than a copy within a size" do
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(png), filename: "screen.png", content_type: "image/png")

    assert_raises(ArgumentError) { blob.variant(rotate: 90, format: :webp).processed }
    assert_equal [ 20, 10 ], ImageFile.new(blob.variant(resize_to_limit: [ 20, 20 ], format: :webp).processed.image.download).size
  end

  test "a chat with an image bomb answers: the image goes with its question, and as a line naming it after" do
    %i[ webp png jpeg ].each do |kind|
      bomb = tiny_image_whose_header_claims(kind, 14_000, 14_000)

      chat = start(:claude, files: [ upload(bomb, kind) ])
      assert_includes sent_text(chat), Base64.strict_encode64(bomb), kind

      chat.messages.create!(role: "assistant", content: "The image didn’t open.")
      chat = Chat.find(chat.id).with_context(offline)
      chat.post "Could you take another look?"
      assert_includes sent_text(chat), "bomb.#{kind} (image/#{kind}, #{bomb.bytesize} bytes)", kind
    end
    assert_equal 0, ActiveStorage::VariantRecord.count
  end

  test "image bombs mailed to an agent don't hold up its run" do
    mail = Mail.new(from: "accounting@dealer.example", subject: "October invoices", body: "The invoices are attached.")
    mail.to = agents(:invoices).email_address
    %i[ webp png jpeg ].each { mail.attachments["bomb.#{it}"] = { mime_type: "image/#{it}", content: tiny_image_whose_header_claims(it, 14_000, 14_000) } }
    receive_inbound_email_from_source mail.to_s

    id, provider = MODELS.fetch(:claude)
    run = Chat.find(agents(:invoices).runs.sole.id).with_context(offline)
    run.with_model(id, provider: provider)

    assert_equal 3, run.messages.questions.sole.attachments.count
    sent = strings_in(sent_body(run)).join("\n")
    %i[ webp png jpeg ].each { assert_includes sent, Base64.strict_encode64(tiny_image_whose_header_claims(it, 14_000, 14_000)), it }
    assert_equal 0, ActiveStorage::VariantRecord.count
  end

  private
    def logged
      log = StringIO.new
      Rails.logger.broadcast_to(logger = ActiveSupport::Logger.new(log))
      yield
      log.string
    ensure
      Rails.logger.stop_broadcasting_to(logger)
    end

    def png
      Vips::Image.black(40, 20).pngsave_buffer
    end

    def upload(bytes, kind)
      Rack::Test::UploadedFile.new(StringIO.new(bytes), "image/#{kind}", original_filename: "bomb.#{kind}")
    end

    def tiny_image_whose_header_claims(kind, width, height)
      canvas = [ width - 1 ].pack("V").byteslice(0, 3) + [ height - 1 ].pack("V").byteslice(0, 3)
      case kind
      when :png
        bytes = Vips::Image.black(8, 8, bands: 4).cast(:ushort).pngsave_buffer(interlace: true, bitdepth: 16)
        header = [ width, height ].pack("NN") + bytes.byteslice(24, 5)
        bytes.byteslice(0, 16) + header + [ Zlib.crc32("IHDR" + header) ].pack("N") + bytes.byteslice(33..)
      when :jpeg
        bytes = Vips::Image.black(8, 8, bands: 3).jpegsave_buffer(interlace: true)
        bytes.dup.tap { it[bytes.index("\xFF\xC2".b) + 5, 4] = [ height, width ].pack("nn") }
      when :webp
        bytes = Vips::Image.black(8, 8).webpsave_buffer(lossless: true, strip: true)
        size = bytes.byteslice(21, 4).unpack1("V") & ~0x0FFF_FFFF | (width - 1) | (height - 1) << 14
        bytes.dup.tap { it[21, 4] = [ size ].pack("V") }
      when :webp_behind_chunks
        chunks = "VP8X".b + [ 10 ].pack("V") + "\0\0\0\0".b + canvas + ("JUNK".b + [ 0 ].pack("V")) * 64 + tiny_image_whose_header_claims(:webp, width, height).byteslice(12..)
        "RIFF".b + [ chunks.bytesize + 4 ].pack("V") + "WEBP".b + chunks
      when :see_through_webp
        bytes = Vips::Image.black(8, 8, bands: 3).bandjoin(128).cast(:uchar).webpsave_buffer(strip: true)
        frame = bytes.index("VP8 ".b) + 8
        bytes.dup.tap { it[24, 6] = canvas; it[frame + 6, 4] = [ width, height ].pack("vv") }
      when :gif
        bytes = Vips::Image.black(8, 8).gifsave_buffer
        frame = bytes.index("\x2C\x00\x00\x00\x00\x08\x00\x08\x00".b)
        bytes.dup.tap { it[6, 4] = it[frame + 5, 4] = [ width, height ].pack("vv") }
      end
    end
end
