require "test_helper"
require "vips"

class UploadTest < ActiveSupport::TestCase
  test "accepts documents, images and text" do
    assert_nil upload(file("invoice.pdf"), file("logo.png"), file("sales.csv")).error
  end

  test "refuses other kinds of files, even when renamed" do
    assert_match "setup.exe isn’t supported", upload(file("setup.exe")).error

    disguised = Rack::Test::UploadedFile.new(file_fixture("setup.exe"), "application/pdf", original_filename: "invoice.pdf")
    assert_match "invoice.pdf isn’t supported", upload(disguised).error
  end

  test "the bytes decide the type: text named .pdf or binary named .csv is refused" do
    text_as_pdf = Rack::Test::UploadedFile.new(StringIO.new("this isn’t a pdf"), "application/pdf", original_filename: "invoice.pdf")
    assert_match "invoice.pdf isn’t supported", upload(text_as_pdf).error

    binary_as_csv = Rack::Test::UploadedFile.new(StringIO.new("\xFF\xFE\x00\x01".b), "text/csv", original_filename: "data.csv")
    assert_match "data.csv isn’t supported", upload(binary_as_csv).error

    notes = Rack::Test::UploadedFile.new(StringIO.new("# Notes\nFebruary"), "application/octet-stream", original_filename: "notes.md")
    assert_nil upload(notes).error
  end

  test "an old Excel file is told from the other files in its container by its name" do
    assert_nil upload(file("statement.xls")).error
    assert_equal "application/vnd.ms-excel", upload(file("statement.xls")).blobs.sole.content_type

    as_word = Rack::Test::UploadedFile.new(file_fixture("statement.xls"), "application/msword", original_filename: "statement.doc")
    assert_match "statement.doc isn’t supported", upload(as_word).error

    as_new_excel = Rack::Test::UploadedFile.new(file_fixture("statement.xls"), FileText::EXCEL, original_filename: "statement.xlsx")
    assert_match "statement.xlsx isn’t supported", upload(as_new_excel).error

    as_add_in = Rack::Test::UploadedFile.new(file_fixture("statement.xls"), "application/vnd.ms-excel", original_filename: "macro.xla")
    assert_match "macro.xla isn’t supported", upload(as_add_in).error

    shouted = Rack::Test::UploadedFile.new(file_fixture("statement.xls"), "application/vnd.ms-excel", original_filename: "STATEMENT.XLS")
    assert_equal "application/vnd.ms-excel", upload(shouted).blobs.sole.content_type

    text_as_xls = Rack::Test::UploadedFile.new(StringIO.new("Date,Amount\n10/01/2026,1250.50\n"), "application/vnd.ms-excel", original_filename: "statement.xls")
    assert_match "statement.xls isn’t supported", upload(text_as_xls).error
  end

  test "values that aren't uploaded files are ignored" do
    assert_not upload("/etc/passwd", "https://example.com/x.pdf").any?
  end

  test "limits the number and size of files" do
    assert_equal "You can add up to 5 files.", upload(*Array.new(6) { file("sales.csv") }).error

    huge = file("invoice.pdf")
    huge.define_singleton_method(:size) { 21.megabytes }
    assert_equal "invoice.pdf is too big. Each file can be up to 20 MB.", upload(huge).error
  end

  test "a large image is kept as the WebP copy 2,576 px long a model is sent, and a small one as itself" do
    wide = image("strip.png", Vips::Image.black(3_000, 100).bandjoin([ 0, 0, 0 ]).pngsave_buffer)

    copy = upload(wide).blobs.sole
    assert_equal [ "strip.webp", "image/webp" ], [ copy.filename.to_s, copy.content_type ]
    assert_equal [ 2_576, 86 ], ImageFile.new(copy.download).size
    assert_includes copy.download, "ALPH", "the copy keeps its transparency"
    assert_equal [ copy ], ActiveStorage::Blob.all.to_a, "the original isn't kept beside it"

    logo = upload(file("logo.png")).blobs.sole
    assert_equal [ "logo.png", file_fixture("logo.png").binread ], [ logo.filename.to_s, logo.download ]
  end

  test "an image heavier than a provider takes is kept as a copy at its own size, and a GIF as its first frame" do
    heavy = image("scan.png", Vips::Image.new_from_memory(Random.bytes(1_400 * 1_300 * 3), 1_400, 1_300, 3, :uchar).pngsave_buffer)
    assert_operator heavy.size, :>, Upload::IMAGE_BYTES

    copy = upload(heavy).blobs.sole
    assert_equal [ 1_400, 1_300 ], ImageFile.new(copy.download).size
    assert_operator copy.byte_size, :<, Upload::IMAGE_BYTES

    gif = upload(image("animation.gif", Vips::Image.black(30, 20).gifsave_buffer, "image/gif")).blobs.sole
    assert_equal [ "animation.webp", "image/webp", [ 30, 20 ] ], [ gif.filename.to_s, gif.content_type, ImageFile.new(gif.download).size ]
  end

  test "an image a mail or a message brought is copied the same way, and one that can't be read is kept as it came" do
    stored = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(Vips::Image.black(4_000, 3_000).pngsave_buffer), filename: "photo.png", content_type: "image/png")
    assert_equal [ 2_576, 1_932 ], ImageFile.new(upload(stored).blobs.sole.download).size

    broken = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("\x89PNG\r\n\x1A\nbroken".b), filename: "broken.png", content_type: "image/png")
    assert_equal [ broken ], upload(broken).blobs
  end

  test "ignores the empty value browsers send with a file field" do
    assert_not upload("").any?
  end

  private
    def upload(*files)
      Upload.new(files)
    end

    def image(name, bytes, type = "image/png")
      Rack::Test::UploadedFile.new(StringIO.new(bytes), type, original_filename: name)
    end

    def file(name)
      Rack::Test::UploadedFile.new(file_fixture(name))
    end
end
