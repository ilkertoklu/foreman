require "test_helper"
require "vips"

class ImageFile::TransformerTest < ActiveSupport::TestCase
  test "Active Storage makes no other variant than a copy within a size" do
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(png), filename: "screen.png", content_type: "image/png")

    assert_raises(ArgumentError) { blob.variant(rotate: 90, format: :webp).processed }
    assert_equal [ 20, 10 ], ImageFile.new(blob.variant(resize_to_limit: [ 20, 20 ], format: :webp).processed.image.download).size
  end

  private
    def png
      Vips::Image.black(40, 20).pngsave_buffer
    end
end
