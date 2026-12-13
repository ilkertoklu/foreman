require "test_helper"

class Chat::ForkingTest < ActiveSupport::TestCase
  RESULT_TEXT = "Revenue rose 18% over the previous quarter"
  SOURCE_URL = "https://drive.corp.example/docs/q3-sales"

  setup do
    @amy, @mike = users(:amy_acme), users(:mike_acme)
    @drive = connect_fake_tools(@amy)
  end

  test "what goes out to everyone watching keeps the results back, and the asker gets them on her own stream" do
    chat = @amy.chats.start("How are Q3 sales?", model: ChatModel.default_for(@amy), project: projects(:budget))
    script_answer

    shared = personal = nil
    personal = capture_turbo_stream_broadcasts([ chat, :messages, @amy ]) do
      shared = capture_turbo_stream_broadcasts([ chat, :messages ]) { respond(chat) }
    end

    assert shared.any?
    shared.each do |stream|
      assert_no_match RESULT_TEXT, stream.to_html
      assert_no_match "drive.corp.example", stream.to_html
    end
    assert shared.select { it["data-withheld-from"] == @amy.id.to_s }.any?
    assert personal.any? { it.to_html.include?(RESULT_TEXT) }
    assert personal.any? { it.to_html.include?(SOURCE_URL) }
    assert personal.none? { it["data-withheld-from"] }
  end

  test "asking again opens the reader's own chat, answered from their connections, on their credits" do
    chat = ask_in_project
    connect_fake_gitlab(@mike)
    answer = chat.messages.answers.order(:id).last
    stub_replies "An answer from Mike’s tools."

    fork = chat.fork_for(@mike, from: answer)
    respond(fork)

    assert_equal [ @mike, answer, projects(:budget) ], [ fork.creator, fork.forked_from, fork.project ]
    assert_equal "How are Q3 sales? · with my sources", fork.title
    assert_equal [ "How are Q3 sales?", "An answer from Mike’s tools." ], fork.messages.order(:id).pluck(:content)
    assert_equal 1, chat.reload.messages.questions.count
    tools = connection_tools(fork)
    assert tools.any? { it.start_with?("gitlab_") }
    assert tools.none? { it.start_with?("fake_tools_") }
    assert_match "Mike", sent_instructions(fork)
    assert_equal [ [ @mike.id, fork.id ] ], CreditCharge.where(usage: fork.ruby_llm_usages).pluck(:user_id, :chat_id)
  end

  test "asking the same answer again opens the same chat" do
    chat = ask_in_project
    answer = chat.messages.answers.order(:id).last

    fork = chat.fork_for(@mike, from: answer)

    assert_no_difference -> { Chat.count } do
      assert_equal fork, chat.fork_for(@mike, from: answer)
    end
  end

  test "the reader's chat holds what they could read before the question, and the model is given nothing more" do
    chat = ask_in_project
    stub_replies "Support has two tickets."
    chat.post("And support?", files: [ Rack::Test::UploadedFile.new(file_fixture("sales.csv"), "text/csv") ])
    respond(chat)
    stub_replies tool_call(:fake_tools_list_tickets, status: "open"), "There are three open tickets."
    connect_fake_tools(@mike)

    fork = chat.fork_for(@mike, from: chat.messages.answers.order(:id).last)
    rendered = ChatAgent.find(fork.id).to_llm.render.to_json
    respond(fork)

    stored = fork.messages.order(:id).map { it.content.to_s }
    assert_equal [ "How are Q3 sales?", "Revenue grew 18%: Q3 Sales Report. See also (only Amy Young sees the link).",
      "And support?" ], stored.first(3)
    assert_equal [ "sales.csv" ], fork.messages.questions.order(:id).last.attachments.map { it.filename.to_s }
    assert_equal 0, RubyLLM::ActiveRecord::ToolCall.where(message_id: fork.messages.where(id: ..fork.messages.questions.maximum(:id)).select(:id)).count
    sent = sent_messages(fork)
    [ sent, rendered, stored.join("\n") ].each do |text|
      assert_no_match RESULT_TEXT, text
      assert_no_match "drive.corp.example", text
      assert_includes text, "Q3 Sales Report"
    end
    assert_includes sent, "Don't repeat the earlier answer"

    stub_replies "OK."
    chat.post("And the open tickets?")
    respond(chat)
    sent = sent_messages(chat)
    assert_no_match "Invoice PDF", sent
    assert_no_match "three open tickets", sent
    assert_includes sent, RESULT_TEXT
  end

  test "the reader's chat asks before every change and loosens nothing, while the owner's keeps her permissions" do
    chat = ask_in_project
    chat.update!(permission_mode: "edits")
    mike_drive = connect_fake_tools(@mike)
    tool = Struct.new(:name, :read_only?, :destructive?).new("fake_tools_create_ticket", false, false)
    stub_replies tool_call(:fake_tools_create_ticket, title: "Q3", body: "Note"), "OK."

    fork = chat.fork_for(@mike, from: chat.messages.answers.order(:id).last)
    fork.update!(permission_mode: "edits")
    respond(fork)

    assert fork.waiting_for_approval?
    assert_includes connection_tools(fork), "fake_tools_create_ticket"
    assert fork.asks_approval_for?(mike_drive, tool)
    assert_not fork.relaxable?
    assert_not chat.reload.asks_approval_for?(@drive, tool)
  end

  test "the reader's chat still asks before every change once the answer it came from is gone" do
    chat = ask_in_project
    fork = chat.fork_for(@mike, from: chat.messages.answers.order(:id).last)
    stub_replies "A new answer."

    chat.ask_again(chat.messages.answers.order(:id).last)
    respond(chat)

    assert_nil fork.reload.forked_from
    assert fork.asks_before_every_change?
  end

  test "what the reader's chat remembers is theirs" do
    chat = ask_in_project
    stub_replies tool_call(:remember, content: "They’re on the sales team."), "Noted."

    fork = chat.fork_for(@mike, from: chat.messages.answers.order(:id).last)
    respond(fork)

    assert_equal [ [ "They’re on the sales team.", fork.id ] ], @mike.memories.pluck(:content, :chat_id)
    assert_empty @amy.memories
  end

  test "an agent's runs and the chat's own creator ask nothing again" do
    chat = ask_in_project
    answer = chat.messages.answers.order(:id).last

    assert_nil chat.fork_for(@amy, from: answer)
    chat.update_column :trigger, "manual"
    assert_nil chat.fork_for(@mike, from: answer)
  end

  test "a teammate's search neither finds a chat by words only in a link they can't see nor quotes the link" do
    chat = ask_in_project

    assert_equal [ chat ], Chat.search("corp", by: @amy).map(&:chat)
    assert_empty Chat.search("corp", by: @mike)

    result = Chat.search("revenue grew", by: @mike).find { it.message&.assistant? }
    assert_equal chat, result.chat
    assert_includes result.text, "Q3 Sales Report"
    assert_no_match "drive.corp.example", result.text
  end

  test "a change waiting for a decision shows what it would do only to the person who decides" do
    chat = @amy.chats.start("Open ticket", model: ChatModel.default_for(@amy), project: projects(:budget), permission_mode: "ask")
    stub_replies tool_call(:fake_tools_create_ticket, title: "Atlas Grocers refund", body: RESULT_TEXT), "OK."
    shared = personal = nil
    personal = capture_turbo_stream_broadcasts([ chat, :messages, @amy ]) do
      shared = capture_turbo_stream_broadcasts([ chat, :messages ]) { respond(chat) }
    end

    assert chat.reload.waiting_for_approval?
    shared.each { assert_no_match "Atlas Grocers", it.to_html }
    assert personal.any? { it.to_html.include?("Atlas Grocers") }
    assert personal.any? { it.to_html.include?("Approve") }
  end

  test "a web page read from what the asker's tools found stays with them, one the question gave is everyone's" do
    chat = ask_in_project
    step = chat.messages.answers.order(:id).first
    found = step.ruby_llm_tool_calls.create!(tool_call_id: "page_found", name: "read_web_page", arguments: { url: SOURCE_URL })
    given = step.ruby_llm_tool_calls.create!(tool_call_id: "page_given", name: "read_web_page", arguments: { url: "https://www.sample.example/refunds" })
    chat.messages.questions.first.update!(content: "How are Q3 sales? Look at https://www.sample.example/refunds too.")

    turns = Chat::ToolActivity::Turns.new(chat, viewer: @mike)
    assert_not turns.reveals?(found)
    assert turns.reveals?(given)
  end

  test "a chat's title, which everyone sees, is written without the asker's private links" do
    chat = ask_in_project
    stub_replies "Q3 sales summary"

    asked = requested_messages { chat.generate_title }.sole

    assert_equal "Q3 sales summary", chat.reload.title
    assert_no_match "drive.corp.example", asked.map { it.content.to_s }.join
  end

  private
    def ask_in_project
      chat = @amy.chats.start("How are Q3 sales?", model: ChatModel.default_for(@amy), project: projects(:budget))
      script_answer
      chat.tap { respond(it) }
    end

    def script_answer
      stub_replies tool_call(:fake_tools_search_documents, query: "Q3 sales"),
        "Revenue grew 18%: [Q3 Sales Report](#{SOURCE_URL}). See also #{SOURCE_URL}."
    end
end
