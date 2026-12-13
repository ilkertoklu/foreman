require "test_helper"
require "action_mailbox/test_helper"

class FileText::PdfTest < ActiveSupport::TestCase
  include RequestBodyTestHelper
  include ActionMailbox::TestHelper

  READS_ANY_PDF = %($stdout.sync = true; puts "ready", 1, '"Read"')

  setup do
    @user = users(:amy_acme)
    @stuck = file_fixture("locking.pdf").binread
  end

  test "reads a PDF's text" do
    assert_includes FileText::Pdf.new(file_fixture("refund.pdf").binread).text, "Refunds are accepted within 14 days of delivery."
  end

  test "counts a PDF's pages without reading them, and a broken one is unreadable" do
    assert_equal 40, FileText::Pdf.new(report(40)).pages
    assert_raises(FileText::Unreadable) { FileText::Pdf.new(report(1).sub("[4 0 R] /Count 1", "[9 0 R]/Count -1")).pages }
  end

  test "a PDF with no pages to read is unreadable" do
    assert_raises(FileText::Unreadable) { FileText::Pdf.new(report(1).sub("[4 0 R] /Count 1", "[9 0 R]/Count -1")).text }
  end

  test "a long PDF goes whole only with the question it came with, and as a line naming it after" do
    chat = start(:claude, files: [ Rack::Test::UploadedFile.new(StringIO.new(report(150)), original_filename: "report.pdf") ])
    assert_includes strings_in(sent_body(chat)).join("\n"), Base64.strict_encode64(report(150))
    chat.messages.create!(role: "assistant", content: "Read it.")
    chat = Chat.find(chat.id).with_context(offline)
    chat.post "What’s on page 5?"

    text = sent_text(chat)
    assert_includes text, "report.pdf (application/pdf, 176.9 KB)"
    assert_no_match Base64.strict_encode64(report(150)).first(100), text
  end

  test "a PDF too long for the model's window goes as the start of its text" do
    chat = start(:claude, files: [ Rack::Test::UploadedFile.new(StringIO.new(report(300)), original_filename: "report.pdf") ])

    text = sent_text(chat)
    assert_includes text, "Page 1. Sales and refunds for October"
    assert_no_match "Page 300.", text
    assert_no_match Base64.strict_encode64(report(300)).first(100), text
  end

  test "a PDF that keeps the reader busy for hours is given up in seconds, and not opened again" do
    log = stub_const(Subprocess, :STARVED_SHARE_OF_A_STEP, 0.01) do
      logged { assert_raises(FileText::Unreadable) { FileText::Pdf.new(@stuck).text } }
    end
    assert_match "PDF not read: it made no progress for 5 s", log
    assert_match "the file's doing", log

    stub_const(FileText::Pdf, :SCRIPT, READS_ANY_PDF) do
      assert_raises(FileText::Unreadable) { FileText::Pdf.new(@stuck.dup).text }
      assert_raises(FileText::Unreadable) { FileText.new(@stuck, "application/pdf").to_s }
    end
  end

  test "a PDF that unpacks past the memory limit is stopped" do
    bomb = report(1, content: deflated_ops(256))

    log = logged do
      stub_const(FileText::Pdf, :MEMORY, 100.megabytes) do
        stub_const(FileText::Pdf, :STEP, 1.minute) { assert_raises(FileText::Unreadable) { FileText::Pdf.new(bomb).text } }
      end
    end
    assert_match(/PDF not read: it (took over 100 MB|stopped)/, log)
    assert_match "the file's doing", log
  end

  test "a reader that doesn't start in time says nothing of the file" do
    stub_const(FileText::Pdf, :SCRIPT, "sleep 60") do
      stub_const(FileText::Pdf, :STARTUP, 0.5.seconds) { assert_raises(FileText::Busy) { FileText::Pdf.new(report(2)).text } }
    end

    assert_includes FileText::Pdf.new(report(2)).text, "Page 2."
  end

  test "a reader stopped from outside, as the kernel does when it's short of memory, isn't held against the PDF" do
    log = logged do
      stub_const(FileText::Pdf, :SCRIPT, %($stdout.sync = true; puts "ready"; Process.kill(:KILL, $$))) do
        assert_raises(FileText::Busy) { FileText::Pdf.new(report(2)).text }
      end
    end

    assert_match "PDF not read: it was stopped from outside (SIGKILL)", log
    assert_match "the machine's doing", log
    assert_includes FileText::Pdf.new(report(2)).text, "Page 2."
  end

  test "a reader that couldn't load is logged with what it said, so a broken install doesn't pass for broken files" do
    log = logged do
      stub_const(FileText::Pdf, :SCRIPT, %(require "json"; require "pdf-reader-gone")) { assert_raises(FileText::Busy) { FileText::Pdf.new(report(2)).text } }
    end

    assert_match "PDF not read: it stopped before it was ready (exit 1)", log
    assert_match "the machine's doing; it said: -e:1:in 'Kernel#require': cannot load such file -- pdf-reader-gone (LoadError)", log
    assert_includes FileText::Pdf.new(report(2)).text, "Page 2."
  end

  test "the reader's error is logged by its name, not its message, which may quote the file" do
    pdf = report(1, content: Zlib::Deflate.deflate("BT /F1 9 Tf 40 800 Td (Page 1.) Tj ET")).sub("/FlateDecode", "/PayrollList")

    log = logged { assert_raises(FileText::Unreadable) { FileText::Pdf.new(pdf).text } }

    assert_match "PDF not read: it stopped (exit 1)", log
    assert_match "the file's doing; it said: PDF::Reader::UnsupportedFeatureError", log
    assert_no_match "PayrollList", log
  end

  test "the reader starts without the server's environment, so no key is there to find" do
    stub_env "FOREMAN_TEST_SECRET" => "sk-secret"

    stub_const(FileText::Pdf, :SCRIPT, %(puts "ready"; puts %w[ FOREMAN_TEST_SECRET PATH HOME ].none? { ENV.key?(it) } ? 1 : 0)) do
      assert_equal "", FileText::Pdf.new(report(1)).text
    end
  end

  test "a chat with a PDF that keeps the reader busy answers: the PDF goes with its question, and as a line naming it after" do
    chat = start(:claude, files: [ upload ])
    assert_includes strings_in(sent_body(chat)).join("\n"), Base64.strict_encode64(@stuck)

    chat.messages.create!(role: "assistant", content: "The file didn’t open.")
    chat = Chat.find(chat.id).with_context(offline)
    chat.post "Could you take another look?"

    assert_includes sent_text(chat), "locking.pdf (application/pdf, 594 bytes)"
  end

  test "on the free model, which reads a PDF's text, one whose text can't be read goes as a line naming it" do
    chat = start(:qwen, files: [ upload ])

    text = sent_text(chat)
    assert_includes text, "locking.pdf (application/pdf, 594 bytes)"
    assert_no_match Base64.strict_encode64(@stuck), text
  end

  test "on the free model, a PDF the machine couldn't read this turn is read when the model next reads it" do
    chat = nil
    stub_const(FileText::Pdf, :SCRIPT, %($stdout.sync = true; puts "ready"; Process.kill(:KILL, $$))) do
      chat = start(:qwen, files: [ Rack::Test::UploadedFile.new(StringIO.new(report(2)), original_filename: "report.pdf") ])
      assert_includes sent_text(chat), "report.pdf (application/pdf, 2.6 KB)"
    end

    assert_includes RubyLLM::ActiveRecord::FileStore.new(Chat.find(chat.id).with_context(offline)).text("report.pdf"), "Page 2."
  end

  test "a PDF mailed to an agent that keeps the reader busy doesn't hold up its run" do
    mail = Mail.new(from: "accounting@dealer.example", subject: "October statement", body: "The statement is attached.")
    mail.to = agents(:invoices).email_address
    mail.attachments["statement.pdf"] = { mime_type: "application/pdf", content: @stuck }
    receive_inbound_email_from_source mail.to_s

    %i[ claude qwen ].each do |model|
      Rails.cache.clear
      id, provider = MODELS.fetch(model)
      run = Chat.find(agents(:invoices).runs.sole.id).with_context(offline)
      run.with_model(id, provider: provider)

      sent = strings_in(sent_body(run)).join("\n")
      if model == :claude
        assert_includes sent, Base64.strict_encode64(@stuck)
      else
        assert_includes sent, "statement.pdf (application/pdf, 594 bytes)"
        assert_no_match Base64.strict_encode64(@stuck), sent
      end
    end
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

    def upload
      Rack::Test::UploadedFile.new(file_fixture("locking.pdf"))
    end

    def report(pages, content: nil)
      objects = [ "<< /Type /Catalog /Pages 2 0 R >>", "<< /Type /Pages /Kids [#{Array.new(pages) { "#{4 + it * 2} 0 R" }.join(" ")}] /Count #{pages} >>",
        "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>" ]
      pages.times do |page|
        stream = content || "BT /F1 9 Tf 40 800 Td 12 TL #{Array.new(20) { "(Page #{page + 1}. Sales and refunds for October) Tj T*" }.join(" ")} ET"
        objects << "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Contents #{5 + page * 2} 0 R /Resources << /Font << /F1 3 0 R >> >> >>"
        objects << "<< /Length #{stream.bytesize}#{" /Filter /FlateDecode" if content} >>\nstream\n".b + stream.b + "\nendstream"
      end

      pdf = +"%PDF-1.4\n".b
      offsets = objects.each_with_index.map { |object, index| pdf.bytesize.tap { pdf << "#{index + 1} 0 obj\n" << object.b << "\nendobj\n" } }
      xref = pdf.bytesize
      pdf << "xref\n0 #{objects.size + 1}\n0000000000 65535 f \n" << offsets.map { format("%010d 00000 n \n", it) }.join
      pdf << "trailer\n<< /Size #{objects.size + 1} /Root 1 0 R >>\nstartxref\n#{xref}\n%%EOF\n"
    end

    def deflated_ops(megabytes)
      deflate = Zlib::Deflate.new(Zlib::BEST_SPEED)
      chunk = "0 0 m " * (1.megabyte / 6)
      (Array.new(megabytes) { deflate.deflate(chunk) } << deflate.finish).join
    end
end
