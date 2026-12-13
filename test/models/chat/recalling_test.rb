require "test_helper"

class Chat::RecallingTest < ActiveSupport::TestCase
  RESULT_TEXT = "Revenue rose 18% over the previous quarter"

  setup do
    @amy, @mike = users(:amy_acme), users(:mike_acme)
    @own = chat_of(@amy, "What is the refund policy?", "Products can be returned within 14 days.")
    @teammates_private = chat_of(@mike, "Mike’s refund notes", "My own refunds list.")
    @teammates_in_project = chat_of(@mike, "Is there a refunds line in the budget?", "Yes, refunds have their own line.", project: projects(:budget))
    @elsewhere = chat_of(users(:zoe_globex), "Globex refund process", "Globex refunds take 30 days.")
  end

  test "searches the person's own chats and the projects' chats, never another's private chat nor the chat it is in" do
    chat = chat_of(@amy, "What did we say about refunds last week?")

    assert_equal [ @own, @teammates_in_project ].map(&:url).sort, found(chat, query: "refund").map { it[:url] }.sort
  end

  test "in a project's chat it searches only that project's chats" do
    chat = chat_of(@amy, "What was the refunds line?", project: projects(:budget))

    assert_equal [ @teammates_in_project.url ], found(chat, query: "refund").map { it[:url] }
  end

  test "an agent's runs stay out of the search" do
    run = agents(:daily_summary).run_later
    run.messages.create!(role: "assistant", content: "I put together today’s refunds summary.")
    chat = chat_of(agents(:daily_summary).creator, "What was the refunds summary?")

    assert_not_includes found(chat, query: "refund").map { it[:url] }, run.url
  end

  test "each passage gives the chat to read, its title and the words that matched" do
    chat = chat_of(@amy, "What did we say?")

    passage = found(chat, query: "returned").sole

    assert_equal "What is the refund policy?", passage[:title]
    assert_equal @own.to_global_id.to_s, passage[:source_id]
    assert_includes passage[:text], "chat_id: #{@own.id}"
    assert_includes passage[:text], "returned within 14 days"
  end

  test "never passes on what a teammate's tools found, nor the links only they may see" do
    connect_fake_tools(@mike)
    asked = @mike.chats.start("How are Q3 sales?", model: ChatModel.default_for(@mike), project: projects(:budget))
    stub_replies tool_call(:fake_tools_search_documents, query: "Q3 sales"), "Revenue grew 18%: [Q3 Sales Report](https://#{PRIVATE_HOST}/docs/q3-sales)."
    respond(asked)
    chat = chat_of(@amy, "What was Q3 revenue?")

    searched = search(chat, query: "revenue").to_json
    read = read(chat, asked.id)

    [ searched, read ].each do |text|
      assert_includes text, "Q3 Sales Report"
      assert_no_match RESULT_TEXT, text
      assert_no_match PRIVATE_HOST, text
    end
    assert_includes read, "How are Q3 sales?"
  end

  test "reads a chat's questions and answers in order, with a link back to it" do
    chat = chat_of(@amy, "Remind me of our refund policy")

    text = read(chat, @own.id)

    assert_includes text, "[What is the refund policy?](#{@own.url})"
    assert_operator text.index("What is the refund policy?\n"), :<, text.index("Products can be returned within 14 days.")
  end

  test "reads only a chat it could have found" do
    chat = chat_of(@amy, "Can you read it?", project: projects(:budget))

    [ @teammates_private, @own, @elsewhere, chat ].each { assert read(chat, it.id)[:error], "#{it.title} was read" }
    assert_includes read(chat, @teammates_in_project.id), "Yes, refunds have their own line."
  end

  test "looks only at chats from the days asked about" do
    travel_to Time.zone.local(2026, 11, 18, 0, 0, 30)
    @own.messages.update_all(created_at: 3.days.ago)
    yesterday = chat_of(@amy, "Yesterday’s refunds meeting", "The meeting covered the refund window.")
    yesterday.messages.update_all(created_at: 1.day.ago)
    chat = chat_of(@amy, "What did we talk about yesterday?")
    day = 1.day.ago.to_date.iso8601

    assert_equal [ yesterday.url ], found(chat, from: day, to: day).map { it[:url] }
    assert_equal [ yesterday.url ], found(chat, query: "refund", from: day, to: day).map { it[:url] }
    assert_equal [ @own.url ], found(chat, query: "refund", to: 2.days.ago.to_date.iso8601).map { it[:url] }
  end

  test "finds nothing without words or days, and says so when nothing matches" do
    chat = chat_of(@amy, "Search")

    assert search(chat)[:error]
    assert search(chat, from: "yesterday")[:error]
    assert_match "No results", search(chat, query: "giraffe")
  end

  test "keeps its answer short however many chats match" do
    12.times { chat_of(@amy, "Refund #{it}", "Refund #{"a long answer " * 200}") }
    chat = chat_of(@amy, "Refunds?")

    passages = found(chat, query: "refund")

    assert_equal Chat::SearchChatsTool::RESULTS, passages.size
    assert_operator search(chat, query: "refund").to_json.size, :<, 12_000
  end

  test "the chat a search read is the answer's source" do
    chat = chat_of(@amy, "What was the refunds line?", project: projects(:budget))
    stub_replies tool_call(:search_chats, query: "refund"), tool_call(:read_chat, chat_id: @teammates_in_project.id), "Refunds have their own line."
    respond(chat)

    assert_equal [ @teammates_in_project.url ], chat.messages.answers.order(:id).last.sources.map(&:url)
  end

  private
    def chat_of(user, question, answer = nil, project: nil)
      user.chats.start(question, model: ChatModel.default_for(user), project: project).tap do |chat|
        chat.messages.create!(role: "assistant", content: answer) if answer
      end
    end

    def search(chat, **arguments)
      tool = Chat::SearchChatsTool.new(chat)
      tool.call(**arguments)
    rescue => error
      tool.rescue_with_handler(error)
    end

    def found(chat, **arguments)
      result = search(chat, **arguments)
      result.is_a?(RubyLLM::SearchResults) ? result.results : []
    end

    def read(chat, id)
      Chat::ReadChatTool.new(chat).call(chat_id: id)
    end
end
