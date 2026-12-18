require "test_helper"

class Chat::KeptResultsTest < ActiveSupport::TestCase
  include CodeExecutionTestHelper, ActiveJob::TestHelper

  SECRET = "Confidential total: $4,812,000"
  REPORT = "#{"Dealer revenue breakdown line. " * 600}#{SECRET} — https://drive.corp.example/docs/full-report"

  setup do
    @amy, @mike = users(:amy_acme), users(:mike_acme)
    connect_fake_tools(@amy)
  end

  def fake_tools
    @fake_tools ||= FakeMCP.company_tools.tool("full_report", "Fetches the whole report.", {}, title: "Get report", read_only: true) { REPORT }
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

    [ @amy.chats.start("Something else", model: ChatModel.default_for(@amy)),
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
    assert Chat::ToolActivity::Turns.new(chat, viewer: @amy).reveals?(kept)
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
    def report_chat
      chat = @amy.chats.start("Summarize the report", model: ChatModel.default_for(@amy), project: projects(:budget), files: [ Rack::Test::UploadedFile.new(file_fixture("refund.pdf")) ])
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
