require "test_helper"

class Chat::FilesTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  WORKBOOK = "import openpyxl\nopenpyxl.Workbook().save('Report.xlsx')"
  SECRET = "Confidential total: $4,812,000"
  REPORT = "#{"Dealer revenue breakdown line. " * 600}#{SECRET} — https://drive.corp.example/docs/full-report"

  setup do
    @user, @mike = users(:amy_acme), users(:mike_acme)
    connect_fake_tools(@user)
  end

  def fake_tools
    @fake_tools ||= FakeMCP.company_tools.tool("full_report", "Fetches the whole report.", {}, title: "Get report", read_only: true) { REPORT }
  end

  test "the code runs on the chat's files and what it writes comes back with its result, under the answer" do
    chat = @user.chats.start("Chart the sales", model: ChatModel.default_for(@user))
    chat.messages.first.attachments.attach(io: StringIO.new("month,sales\nJanuary,120\nFebruary,80"), filename: "sales.csv", content_type: "text/csv")
    stub_replies run_code("import pandas as pd\nprint(pd.read_csv('attachments/sales.csv')['sales'].sum())\n#{CHART}"), "The chart is ready."

    respond(chat)

    assert chat.reload.idle?, chat.reply_error
    tool_call = RubyLLM::ActiveRecord::ToolCall.find_by!(name: "run_code")
    assert_nil tool_call.approval, "running code in the sandbox changes nothing, so it doesn't ask"
    assert_equal [ 0, "200\n", [ "chart.png" ] ], code_report.values_at("exit_code", "stdout", "files")

    chart = tool_call.result.attachments.sole
    assert_equal [ "chart.png", "image/png" ], [ chart.filename.to_s, chart.content_type ]
    assert_equal [ chart ], chat.made_files[tool_call.tool_call_id]
  end

  test "the model is told to use code while the account allows it" do
    chat = @user.chats.start("What’s the average?", model: ChatModel.default_for(@user))
    chat.messages.first.attachments.attach(io: StringIO.new("a\n1"), filename: "data.csv", content_type: "text/csv")

    respond(chat)

    assert_match "run Python with run_code", sent_instructions(chat)
    assert_match "The chat's files are in the code's attachments/ folder: data.csv.", sent_instructions(chat)
    assert_no_match "reads PDFs", sent_instructions(chat)
  end

  test "the tool runs Python alone" do
    chat = @user.chats.start("What’s the average?", model: ChatModel.default_for(@user))

    assert_equal [ :python ], ChatAgent.find(chat.id).tools[:run_code].languages
  end

  test "the model is told the code reads no PDF, so it reads a PDF from what the chat sends it" do
    chat = @user.chats.start("What’s in the report?", model: ChatModel.default_for(@user))
    chat.messages.first.attachments.attach(io: file_fixture("refund.pdf").open, filename: "refund.pdf", content_type: "application/pdf")

    respond(chat)

    assert_match "The chat's files are in the code's attachments/ folder: refund.pdf. The code has no library that reads PDFs; don't try to open PDFs with run_code", sent_instructions(chat)
  end

  test "code builds a Word file on the organization's template, under the answer to download" do
    DocumentTemplate.upload(@user.account, office_upload(:word))
    chat = @user.chats.start("Meeting notes, as a Word file", model: ChatModel.default_for(@user))
    stub_replies run_code(<<~PY), "Meeting notes.docx is ready."
      import docx
      document = docx.Document("templates/word/template.docx")
      document.add_paragraph("Decision: prices change on November 1.")
      document.save("Meeting notes.docx")
    PY

    respond(chat)

    assert chat.reload.idle?, chat.reply_error
    assert_match "Start a file of these types from its template; keep the template's styles, layouts and fonts, and delete its sample content: templates/word/template.docx (account template).", sent_instructions(chat)
    assert_no_match "template.main+xml", sent_instructions(chat)
    note = chat.made_files.values.flatten.sole
    assert_equal [ "Meeting notes.docx", FileText::WORD ], [ note.filename.to_s, note.content_type ]
    assert FileText.new(note.download, FileText::WORD).to_s.end_with?("\nDecision: prices change on November 1.")
  end

  test "the model is told how to open a template saved as a template file" do
    DocumentTemplate.upload(@user, office_upload(:powerpoint, filename: "Company.potx"))
    chat = @user.chats.start("Make a presentation", model: ChatModel.default_for(@user))

    respond(chat)

    assert_match "templates/powerpoint/Company.potx (personal template)", sent_instructions(chat)
    assert_match "change the template.main+xml type in [Content_Types].xml to document.main+xml for Word or presentation.main+xml for PowerPoint", sent_instructions(chat)
  end

  test "an account that turns code off never offers it, to chats or to agents' runs" do
    @user.account.update!(code_execution_enabled: false)

    chat = @user.chats.start("What’s the average?", model: ChatModel.default_for(@user)).tap { respond(it) }
    assert_not_includes offered_tools(chat), "run_code"
    assert_no_match "run_code", sent_instructions(chat)
    assert_match "Running code is turned off for this account, so you can't create Word, Excel or PowerPoint files", sent_instructions(chat)

    run = agents(:daily_summary).run_later.tap { respond(it) }
    assert_not_includes offered_tools(run), "run_code"
  end

  test "a process without a sandbox doesn't offer the tool" do
    chat = @user.chats.start("What’s the average?", model: ChatModel.default_for(@user))
    with_sandbox(nil) do
      respond(chat)

      assert_not_includes offered_tools(chat), "run_code"
      assert_no_match "run_code", sent_instructions(chat)
    end
  end

  test "a report too long to send whole is read whole, for how the run ended and the files it wrote" do
    chat = @user.chats.start("Long dump", model: ChatModel.default_for(@user))
    stub_replies run_code("print('x' * 30000)\nopen('dump.txt', 'w').write('ok')"), "The dump is ready."
    respond(chat)

    run = RubyLLM::ActiveRecord::ToolCall.find_by!(name: "run_code")
    assert run.result.spilled_path
    assert_equal [ "dump.txt" ], chat.made_files[run.tool_call_id].map { it.filename.to_s }
    assert_equal [ 1, 0 ], code_line(chat).then { [ it.ran, it.failed ] }

    chat.post "Once more"
    stub_replies run_code("print('x' * 30000)\nraise SystemExit(3)"), "That didn’t work."
    respond(chat)

    assert RubyLLM::ActiveRecord::ToolCall.where(name: "run_code").order(:id).last.result.spilled_path
    assert_equal [ 0, 1 ], code_line(chat).then { [ it.ran, it.failed ] }
  end

  test "the seconds of a step's runs are each run's own, though they started together" do
    chat = @user.chats.start("Two calculations", model: ChatModel.default_for(@user))
    stub_replies reply_with(tool_calls: [ run_code("import time\ntime.sleep(1)"), run_code("print(2)") ]), "Done."
    respond(chat)

    calls = RubyLLM::ActiveRecord::ToolCall.where(name: "run_code").includes(:result).order(:id)
    line = Chat::ToolActivity.new(calls, connections: []).lines.sole
    assert_equal 2, line.ran
    assert_operator line.seconds, :>=, 1
    assert_operator to_the_microsecond(line.seconds), :<=, to_the_microsecond(calls.map { it.result.created_at }.max - calls.first.created_at), "the second run isn't counted from when the first started"
  end

  test "a link the code printed is a source as printed, without the line break its JSON result escapes" do
    chat = @user.chats.start("Where’s the contract", model: ChatModel.default_for(@user))
    stub_replies run_code(%(print("https://drive.corp.example/harbor-contract")\nprint("https://drive.corp.example/appendix\\tdone"))), "Found it."
    respond(chat)

    assert_equal %w[ https://drive.corp.example/harbor-contract https://drive.corp.example/appendix ], chat.messages.answers.last.sources.map(&:url)
  end

  test "a link the code printed as JSON is a source without the backslash its quote is escaped with" do
    chat = @user.chats.start("Where’s the quote", model: ChatModel.default_for(@user))
    stub_replies run_code(%(import json\nprint(json.dumps({"url": "https://drive.corp.example/quote"})))), "Found it."
    respond(chat)

    assert_equal %w[ https://drive.corp.example/quote ], chat.messages.answers.last.sources.map(&:url)
  end

  test "code reads the chat's files whole, though the model was sent only part of one" do
    chat = @user.chats.start("Add them all up", model: ChatModel.default_for(@user))
    rows = "amount\n" + "1\n" * 40_000
    chat.messages.first.attachments.attach(io: StringIO.new(rows), filename: "long.csv", content_type: "text/csv")
    stub_replies run_code("print(len(open('attachments/long.csv').read()))"), "Added them up."
    sent = sent_conversation(chat)

    respond(chat)

    assert_includes sent, "amount\n1\n"
    assert_operator sent.size, :<, rows.size
    assert_equal "#{rows.size}\n", code_report["stdout"]
  end

  test "a code run is a usage of the account's that costs no credits and isn't a model request" do
    chat = @user.chats.start("Calculate", model: ChatModel.default_for(@user))
    stub_replies run_code("print(1)"), "1."

    assert_no_difference -> { @user.account.free_requests_today } do
      respond(chat)
    end

    usage = chat.ruby_llm_usages.find_by!(provider: "sandbox")
    assert_equal [ "code_execution", "CodeSandbox", "succeeded", @user.account ], [ usage.operation, usage.model, usage.status, usage.owner ]
    assert_operator usage.server_tool_use["code_execution_seconds"], :>, 0
    assert_equal 0, CreditCharge.find_by!(usage: usage).amount
  end

  test "asking again takes the files the code made with it" do
    chat = @user.chats.start("Give me an Excel file", model: ChatModel.default_for(@user))
    stub_replies run_code(WORKBOOK), "Report.xlsx is ready."
    respond(chat)

    stub_replies "No file this time."
    assert chat.ask_again(chat.messages.answers.order(:id).last)
    respond(chat.reload)

    assert_empty chat.made_files
  end

  test "trying a failed answer again keeps the files its code made without running the code again" do
    chat = @user.chats.start("Give me an Excel file", model: ChatModel.default_for(@user))
    stub_replies run_code(WORKBOOK), RubyLLM::ServerError.new("boom")
    respond(chat)
    run = RubyLLM::ActiveRecord::ToolCall.find_by!(name: "run_code")
    run.result.attachments.detach
    assert chat.failed?

    stub_replies "Report.xlsx is ready."
    assert chat.ask_again(chat.messages.questions.last)
    respond(chat)

    assert_equal run, chat.tool_calls.sole
    assert_equal [ "Report.xlsx" ], chat.made_files[run.tool_call_id].map { it.filename.to_s }
    assert_equal "Report.xlsx is ready.", chat.messages.last.content
  end

  test "a message posted onto an unanswered code run waits in the queue, and joins once the run is answered" do
    chat = @user.chats.start("Give me an Excel file", model: ChatModel.default_for(@user))
    stub_replies run_code(WORKBOOK), "OK."
    respond(chat)
    asked = RubyLLM::ActiveRecord::ToolCall.find_by!(name: "run_code").message
    chat.messages.where(id: asked.id + 1..).destroy_all
    chat = Chat.find(chat.id)

    chat.post("New question")
    assert_equal 1, chat.messages.questions.count
    assert_equal "New question", chat.queued_messages.sole.content

    stub_replies "The report is ready, and your new question is answered too."
    respond(chat)

    question = chat.messages.questions.order(:id).last
    assert_equal "New question", question.content
    assert_operator RubyLLM::ActiveRecord::ToolCall.find_by!(name: "run_code").result_id, :<, question.id
  end

  test "the report email carries the files a run's code made" do
    run = agents(:daily_summary).run_later
    stub_replies run_code(WORKBOOK), "Report.xlsx is ready."
    respond(run)

    mail = AgentMailer.run_finished(run)

    assert_equal [ "Report.xlsx" ], mail.attachments.map(&:filename)
    assert_match "Report.xlsx", mail.text_part.body.to_s
  end

  test "a long result is kept in the asker's chat, and its start is all the model gets until it reads the rest" do
    chat = report_chat

    assert_equal [ "refund.pdf", spilled(chat) ], store(chat).list.map(&:path)
    assert_includes store(chat).read(spilled(chat)).force_encoding(Encoding::UTF_8), SECRET
    sent = sent_messages(chat)
    assert_no_match SECRET, sent
    assert_includes sent, spilled(chat)

    stub_replies tool_call(:read_file, path: spilled(chat), offset: 1, unit: "characters", limit: 50_000), "The total is $4,812,000."
    chat.post "What’s the total?"
    respond(chat)
    assert_includes sent_tool_results(chat).last, SECRET
  end

  test "a reader's own chat has none of the asker's kept results, and can't read or search them" do
    chat = report_chat
    fork = chat.fork_for(@mike, from: chat.messages.answers.order(:id).last)
    stub_replies tool_call(:read_file, path: spilled(chat)), tool_call(:search_files, query: "Confidential total"), tool_call(:list_files), "I can’t see it."
    respond(fork)

    assert_equal [ "refund.pdf" ], store(fork).list.map(&:path), "the question's file is the reader's too, as the page shows it"
    results = fork.messages.where(role: "tool").order(:id).map(&:content)
    assert JSON.parse(results.first)["error"], "reading the asker's kept result is refused"
    assert_not_includes results.second, SECRET
    assert_no_match "results/", results.third
    sent = sent_messages(fork)
    assert_no_match SECRET, sent
    assert_no_match "drive.corp.example", sent
    assert_no_match SECRET, ChatAgent.find(fork.id).to_llm.render.to_json
    assert_empty RubyLLM::ActiveRecord::ChatFile.where(chat: fork).where("path LIKE 'results/%'")
  end

  test "another chat, of the same person or of another account, sees none of a chat's files" do
    chat = report_chat
    path = spilled(chat)

    [ @user.chats.start("Something else", model: ChatModel.default_for(@user)),
      users(:zoe_globex).chats.start("Hello", model: ChatModel.default_for(users(:zoe_globex))) ].each do |other|
      stub_replies tool_call(:read_file, path: path), tool_call(:read_file, path: "refund.pdf"), "Nothing there."
      respond(other)

      assert_empty store(other).list
      other.messages.where(role: "tool").each { assert JSON.parse(it.content)["error"] }
      assert_no_match SECRET, sent_messages(other)
    end
  end

  test "code reads only its own chat's files" do
    chat = report_chat
    fork = chat.fork_for(@mike, from: chat.messages.answers.order(:id).last)

    stub_replies tool_call(:run_code, language: "python", code: "print(open('#{spilled(chat)}').read()[-120:])", files: [ spilled(chat) ]), "Read it."
    chat.post "Check the last line with code"
    respond(chat)
    assert_includes code_report["stdout"], SECRET

    stub_replies tool_call(:run_code, language: "python", code: "import os\nprint(sorted(os.listdir('attachments')))", files: [ spilled(chat) ]),
      run_code("import os\nprint(sorted(os.listdir('attachments')), os.path.exists('results'))"),
      "Nothing there."
    respond(fork)

    refused, listed = fork.messages.where(role: "tool").order(:id).map(&:content)
    assert JSON.parse(refused)["error"], "code can't take the asker's kept result"
    assert_equal "['refund.pdf'] False\n", JSON.parse(listed)["stdout"]
  end

  test "a teammate sees what the model read of the files everyone sees, never of the results kept aside; a guest sees neither" do
    chat = report_chat
    stub_replies reply_with(tool_calls: [ tool_call(:read_file, path: "refund.pdf"), tool_call(:read_file, path: spilled(chat)), tool_call(:search_files, query: "total"), tool_call(:list_files) ]),
      "Read it."
    chat.post "Look at all of them"
    respond(chat)
    guest = users(:customer_acme)

    pdf, kept, search, list = RubyLLM::ActiveRecord::ToolCall.where(name: Chat::Files::TOOLS).order(:id).to_a
    teammate = Chat::ToolActivity::Turns.new(chat, viewer: @mike)
    assert teammate.reveals?(pdf)
    assert teammate.reveals?(list)
    assert_not teammate.reveals?(kept)
    assert_not teammate.reveals?(search), "a search with no folder reaches the kept results"
    assert Chat::ToolActivity::Turns.new(chat, viewer: @user).reveals?(kept)
    [ pdf, kept, search, list ].each { assert_not Chat::ToolActivity::Turns.new(chat, viewer: guest).reveals?(it) }
  end

  test "a file the model read back is no file it made: nobody downloads it through the answer" do
    chat = report_chat
    stub_replies tool_call(:read_file, path: "logo.png"), "Read it."
    chat.post "Look at the logo again", files: [ Rack::Test::UploadedFile.new(file_fixture("logo.png")) ]
    respond(chat)

    read_back = ActiveStorage::Attachment.find_by!(record_type: Message.name, record_id: chat.file_readings)
    assert_equal "logo.png", read_back.filename.to_s
    assert_empty chat.made_files
  end

  test "deleting a chat or its account removes its files and the results kept aside" do
    chats = [ report_chat, report_chat ]
    blobs = chats.map { |chat| RubyLLM::ActiveRecord::ChatFile.where(chat: chat).map { it.file.blob } }.flatten
    assert_equal 4, blobs.size

    chats.first.destroy
    perform_enqueued_jobs
    assert_empty RubyLLM::ActiveRecord::ChatFile.where(chat_id: chats.first.id)
    blobs.first(2).each { assert_not ActiveStorage::Blob.exists?(it.id), it.filename.to_s }

    accounts(:acme).incinerate
    perform_enqueued_jobs
    assert_empty RubyLLM::ActiveRecord::ChatFile.where(chat_id: chats.map(&:id))
    blobs.each { assert_not ActiveStorage::Blob.exists?(it.id), it.filename.to_s }
  end

  test "reading the kept results costs the model requests it takes, and nothing more" do
    chat = report_chat
    stub_replies tool_call(:read_file, path: spilled(chat)), "The total is $4,812,000."
    chat.post "What’s the total?"

    assert_difference -> { chat.ruby_llm_usages.count } => 2, -> { CreditCharge.where(chat: chat).count } => 2 do
      respond(chat)
    end
    assert_equal [ "chat" ], chat.ruby_llm_usages.distinct.pluck(:operation)
  end

  private
    def code_line(chat)
      step = chat.messages.answers.where(id: chat.tool_calls.select(:message_id)).order(:id).last
      Chat::ToolActivity::Turns.new(chat).working_on(step).lines.find(&:runs?)
    end

    def to_the_microsecond(seconds)
      seconds.round(6)
    end

    def report_chat
      chat = @user.chats.start("Summarize the report", model: ChatModel.default_for(@user), project: projects(:budget), files: [ Rack::Test::UploadedFile.new(file_fixture("refund.pdf")) ])
      stub_replies tool_call(:fake_tools_full_report), "The report is long, so here’s a summary."
      respond(chat)
      chat
    end

    def spilled(chat)
      chat.messages.where(role: "tool").filter_map(&:spilled_path).first
    end

    def store(chat)
      RubyLLM::ActiveRecord::FileStore.new(Chat.find(chat.id))
    end
end
