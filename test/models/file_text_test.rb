require "test_helper"

class FileTextTest < ActiveSupport::TestCase
  test "HTML loses its styles and scripts and keeps its paragraphs and characters" do
    html = "<html><head><style>p{color:red}</style><script>x()</script></head><body><p>Invoice no: 118</p><p>Amount: $1,250 &amp; tax<br>Due: November — “net 30”</p></body></html>"

    assert_equal "Invoice no: 118\nAmount: $1,250 & tax\nDue: November — “net 30”", FileText.new(html, "text/html").to_s
  end

  test "binary bytes aren't text" do
    assert_nil FileText.utf8("\x00\x01\xFF".b)
  end

  test "a broken Office file is unreadable" do
    assert_raises(FileText::Unreadable) { FileText.new("not a zip", FileText::WORD).to_s }
  end

  test "a type it doesn't read gives no text" do
    assert_equal "", FileText.new("GIF89a", "image/gif").to_s
  end

  test "spreadsheet rows keep empty cells in place and read dates as dates" do
    package = Axlsx::Package.new
    package.workbook.add_worksheet(name: "Prices") do |sheet|
      sheet.add_row [ "Product", "Stock", "Price", "Due" ]
      sheet.add_row [ "Coffee", nil, 6420, Date.new(2026, 10, 27) ]
    end

    text = FileText.new(package.to_stream.read, FileText::EXCEL).to_s

    assert_includes text, "Product\tStock\tPrice\tDue"
    assert_includes text, "Coffee\t\t6420\t2026-10-27"
  end

  test "an Office file that unpacks far beyond what it claims is refused before it fills memory" do
    bomb = lying_zip(office_bytes(:word), "word/document.xml", unpacked: 256.megabytes)

    growth = peak_memory_growth { assert_raises(FileText::Unreadable) { FileText.new(bomb, FileText::WORD).to_s } }

    assert_operator growth, :<, 256.megabytes
  end

  test "a zip declaring more parts than an Office file has is refused from the count alone" do
    zip = office_bytes(:word).b
    count = 2_001
    end_of_directory = zip.rindex([ 0x06054b50 ].pack("V"))
    zip[end_of_directory + 8, 8] = [ count, count, count * 46 ].pack("vvV")

    assert_raises(FileText::Unreadable) { FileText.new(zip, FileText::WORD).to_s }
  end

  test "an Office file with a part outside its package is read from its own parts" do
    package = office_parts(office_bytes(:word))
    package["../../outside.xml"] = "<x>From outside</x>"

    assert_equal FileText.new(office_bytes(:word), FileText::WORD).to_s, FileText.new(office_zip(package), FileText::WORD).to_s
  end

  test "an Office part that declares entities has them left as they are" do
    package = office_parts(office_bytes(:word))
    package["word/document.xml"] = package["word/document.xml"].sub("?>", %(?><!DOCTYPE w:document [<!ENTITY drink "Coffee">]>)).sub(%r{(?<=<w:t>)[^<]+}, "&drink;")

    assert_no_match "Coffee", FileText.new(office_zip(package), FileText::WORD).to_s
  end

  private
    def lying_zip(bytes, name, unpacked:)
      parts = office_parts(bytes).except(name)
      chunk = " " * 1.megabyte

      zip = Zip::OutputStream.write_buffer do |out|
        parts.each { |part, content| out.put_next_entry(part); out.write(content) }
        out.put_next_entry(name)
        (unpacked / chunk.bytesize).times { out.write(chunk) }
      end.string

      zip[zip.index(name) - 30 + 22, 4] = [ 1.kilobyte ].pack("V")
      zip[zip.rindex(name) - 46 + 24, 4] = [ 1.kilobyte ].pack("V")
      zip
    end

    def peak_memory_growth
      GC.start
      GC.disable
      before = resident_bytes
      yield
      resident_bytes - before
    ensure
      GC.enable
      GC.start
    end

    def resident_bytes
      `ps -o rss= -p #{Process.pid}`.to_i * 1.kilobyte
    end
end
