require "test_helper"

class AgentsMailboxTest < ActionMailbox::TestCase
  test "mail to an agent's address runs it with the message" do
    assert_difference -> { agents(:invoices).runs.count }, 1 do
      receive_inbound_email_from_mail to: agents(:invoices).email_address, from: "billing@supplier.example",
        subject: "October invoice", body: "Total $12,500, due November 15."
    end

    content = agents(:invoices).runs.first.messages.sole.content
    assert_match "Subject: October invoice", content
    assert_match "Total $12,500", content
  end

  test "the header names the sender, reads the date in the app's time zone and leaves one blank line before the text" do
    source = <<~MAIL
      From: =?UTF-8?B?#{[ "Zoë Turner" ].pack("m0")}?= <zoe@customer.example>
      To: #{agents(:invoices).email_address}
      Subject: Extra credits
      Date: Thu, 03 Dec 2026 16:29:51 -0500
      Content-Type: text/plain; charset=UTF-8

      Hello,
    MAIL
    receive_inbound_email_from_source source

    assert_includes agents(:invoices).runs.first.messages.sole.content, <<~TEXT
      From: Zoë Turner <zoe@customer.example>
      Subject: Extra credits
      Date: Thursday, December 3, 2026, 21:29

      Hello,
    TEXT
  end

  test "mail with only an attachment still runs the agent and names the file" do
    mail = Mail.new do
      from "billing@supplier.example"
      subject "October invoice"
    end
    mail.to = agents(:invoices).email_address
    mail.add_file filename: "invoice-2026-118.pdf", content: "%PDF-1.4 fake"

    receive_inbound_email_from_source mail.to_s

    message = agents(:invoices).runs.first.messages.sole
    assert_match "Subject: October invoice", message.content
    assert_match "Attachments: invoice-2026-118.pdf", message.content
    assert_equal [ "invoice-2026-118.pdf" ], message.attachments.map { it.filename.to_s }

    run = agents(:invoices).runs.first
    respond(run)
    assert run.reload.idle?, run.reply_error
  end

  test "unreadable attachments are named but not sent" do
    mail = Mail.new { from "a@b.example"; subject "Archive" }
    mail.to = agents(:invoices).email_address
    mail.add_file filename: "archive.zip", content: "PK fake"

    receive_inbound_email_from_source mail.to_s

    message = agents(:invoices).runs.first.messages.sole
    assert_match "Unreadable attachments (not attached): archive.zip", message.content
    assert_not message.attachments.attached?
  end

  test "attachments go to the run; unsupported ones are named instead" do
    receive_inbound_email_from_mail to: agents(:invoices).email_address, from: "billing@supplier.example", subject: "Invoice" do |mail|
      mail.text_part { body "The invoice is attached." }
      mail.attachments["invoice.pdf"] = file_fixture("invoice.pdf").binread
      mail.attachments["setup.exe"] = file_fixture("setup.exe").binread
    end

    message = agents(:invoices).runs.first.messages.sole
    assert_equal [ "invoice.pdf" ], message.attachments.map { it.filename.to_s }
    assert_match "Unreadable attachments (not attached): setup.exe", message.content
    assert_match "1 file attached", message.content
  end

  test "attachments aren't kept when no model can run the agent" do
    Rails.configuration.x.chat_models = []

    assert_no_difference -> { ActiveStorage::Blob.where(filename: "invoice.pdf").count } do
      receive_inbound_email_from_mail to: agents(:invoices).email_address, from: "billing@supplier.example", subject: "Invoice" do |mail|
        mail.text_part { body "The invoice is attached." }
        mail.attachments["invoice.pdf"] = file_fixture("invoice.pdf").binread
      end
    end
  end

  test "inline signature images are not attachments" do
    mail = Mail.new { from "billing@supplier.example"; subject "Invoice" }
    mail.to = agents(:invoices).email_address
    mail.attachments.inline["image001.png"] = file_fixture("logo.png").binread
    logo = mail.attachments["image001.png"].url
    mail.html_part = Mail::Part.new { content_type "text/html; charset=UTF-8"; body "<p>Attached.</p><img src=\"#{logo}\">" }
    mail.attachments["invoice.pdf"] = file_fixture("invoice.pdf").binread

    receive_inbound_email_from_source mail.to_s

    message = agents(:invoices).runs.first.messages.sole
    assert_equal [ "invoice.pdf" ], message.attachments.map { it.filename.to_s }
    assert_no_match "image001", message.content
  end

  test "a file the mail app marks inline, as Apple Mail does with PDFs, still reaches the run" do
    mail = Mail.new { from "billing@supplier.example"; subject "Invoice" }
    mail.to = agents(:invoices).email_address
    mail.text_part = Mail::Part.new { body "Attached." }
    mail.attachments.inline["invoice.pdf"] = file_fixture("invoice.pdf").binread

    receive_inbound_email_from_source mail.to_s

    assert_equal [ "invoice.pdf" ], agents(:invoices).runs.first.messages.sole.attachments.map { it.filename.to_s }
  end

  test "an old Excel file reaches the run, and its code, byte for byte" do
    workbook = file_fixture("statement.xls").binread
    mail = Mail.new { from "billing@supplier.example"; subject "Statement" }
    mail.to = agents(:invoices).email_address
    mail.text_part = Mail::Part.new { body "Attached." }
    mail.attachments["statement.xls"] = { mime_type: "application/vnd.ms-excel", content: workbook }

    receive_inbound_email_from_source mail.to_s

    run = agents(:invoices).runs.first
    file = run.messages.sole.attachments.sole
    assert_equal [ "statement.xls", "application/vnd.ms-excel" ], [ file.filename.to_s, file.content_type ]

    stub_replies run_code("import hashlib, pandas as pd\nprint(hashlib.sha256(open('attachments/statement.xls', 'rb').read()).hexdigest())\nprint(len(pd.read_excel('attachments/statement.xls')))"),
      "Read the statement."
    respond(run)

    assert run.reload.idle?, run.reply_error
    digest, rows = code_report["stdout"].lines.map(&:chomp)
    assert_equal Digest::SHA256.hexdigest(workbook), digest
    assert_operator rows.to_i, :>, 0
  end

  test "HTML mail loses its styles and keeps its paragraphs and characters" do
    source = <<~MAIL
      From: billing@supplier.example
      To: #{agents(:invoices).email_address}
      Subject: Invoice
      Content-Type: text/html; charset=UTF-8

      <html><head><style>p{color:red}</style></head><body><p>Invoice no: 118</p><p>Amount: $1,250 &amp; tax</p></body></html>
    MAIL
    receive_inbound_email_from_source source

    content = agents(:invoices).runs.first.messages.sole.content
    assert_match "Invoice no: 118\nAmount: $1,250 & tax", content
    assert_no_match "color", content
  end

  test "an address lowercased on its way still reaches the agent" do
    agents(:invoices).update!(token: "InvoicesToken0000000000000000003")

    assert_difference -> { agents(:invoices).runs.count }, 1 do
      receive_inbound_email_from_mail to: agents(:invoices).email_address.downcase, from: "billing@supplier.example",
        subject: "Invoice", body: "Attached."
    end
  end

  test "a flood of mail bounces once the hourly limit is reached" do
    agent = agents(:invoices)
    Agent::EMAIL_RUNS_PER_HOUR.times { agent.runs.create!(account: agent.account, creator: agent.creator, model: "fake-model", provider: "fake", trigger: "email") }

    inbound = receive_inbound_email_from_mail to: agent.email_address, from: "a@b.example", subject: "x", body: "y"
    assert inbound.bounced?

    travel 61.minutes do
      inbound = receive_inbound_email_from_mail to: agent.email_address, from: "a@b.example", subject: "x", body: "y"
      assert_not inbound.bounced?
    end
  end

  test "mail to an unknown or paused agent bounces" do
    agents(:invoices).create_pause!

    inbound = receive_inbound_email_from_mail to: agents(:invoices).email_address, from: "a@b.example", subject: "x", body: "y"
    assert inbound.bounced?
    assert receive_inbound_email_from_mail(to: "agent-missing@#{Rails.configuration.x.inbound_email_domain}", from: "a@b.example", subject: "x", body: "y").bounced?
  end

  test "mail to the address of an agent that doesn't take email bounces" do
    inbound = receive_inbound_email_from_mail to: agents(:github_triage).email_address, from: "a@b.example", subject: "x", body: "y"

    assert inbound.bounced?
    assert_empty agents(:github_triage).runs
  end

  test "a scheduled agent that also accepts its addresses runs from mail" do
    agent = agents(:daily_summary)
    agent.update!(accepts_addresses: true)

    assert_difference -> { agent.runs.count }, 1 do
      receive_inbound_email_from_mail to: agent.email_address, from: "x@y.example", subject: "Invoice", body: "Attached"
    end
    assert agent.runs.first.triggered_by_email?
  end
end
