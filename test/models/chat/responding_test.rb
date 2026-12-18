require "test_helper"

class Chat::RespondingTest < ActiveSupport::TestCase
  setup do
    @user = users(:amy_acme)
    @connection = connect_fake_tools(@user)
  end

  test "the model sees the creator's connected tools" do
    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user)).tap { respond(it) }

    assert_includes offered_tools(chat), "fake_tools_search_documents"
  end

  test "another person's connections stay out of the chat" do
    chat = users(:mike_acme).chats.start("Hello", model: ChatModel.default_for(users(:mike_acme))).tap { respond(it) }

    assert_empty connection_tools(chat)
  end

  test "a tool call runs on the server and the answer cites its links" do
    chat = @user.chats.start("Where’s the sales report?", model: ChatModel.default_for(@user))
    stub_replies tool_call(:fake_tools_search_documents, query: "sales"), "The Q3 report is in Drive."

    respond(chat)

    assert_equal [ { name: "search_documents", arguments: { "query" => "sales" } } ], fake_tools.calls
    answer = chat.messages.order(:id).last
    assert_equal "The Q3 report is in Drive.", answer.content
    assert_includes answer.sources.map(&:url), "https://drive.corp.example/docs/q3-sales"
  end

  test "a tool's search results are cited only by their web links" do
    results = RubyLLM::SearchResults.new({ title: "Report", url: "https://drive.corp.example/docs/q3-sales", text: "Q3" }, { title: "Trap", url: "javascript:alert(1)", text: "x" })
    fake_tools.tool("search_pages", "Search pages", { query: :string }, read_only: true) { results.to_json }
    stub_replies tool_call(:fake_tools_search_pages, query: "sales"), "The Q3 report is in Drive."
    chat = @user.chats.start("Where’s the sales report?", model: ChatModel.default_for(@user))

    respond(chat)

    assert_equal [ "https://drive.corp.example/docs/q3-sales" ], chat.messages.order(:id).last.sources.map(&:url)
  end

  test "tool steps morph only this turn's messages, and the whole chat is drawn once at the end" do
    chat = @user.chats.start("Where’s the sales report?", model: ChatModel.default_for(@user))
    stub_replies tool_call(:fake_tools_search_documents, query: "sales"), "The Q3 report is in Drive."

    streams = capture_turbo_stream_broadcasts([ chat, :messages ]) { respond(chat) }

    tool_message = chat.messages.find_by(role: "assistant", content: [ nil, "" ])
    step = streams.find { it["target"] == "message_#{tool_message.id}" && it["method"] == "morph" }
    assert_match %r{Fake Tools</span>.*Search documents}m, step.to_html
    assert_equal 1, streams.count { it["target"] == "messages" && it["action"] == "replace" }
  end

  test "a tool that times out leaves no deleted message on the page" do
    fake_tools.tool("slow_search", "Slow search", { query: :string }, read_only: true) { "3 reports" }
    fail_tool_calls_in_the_transport_with Faraday::TimeoutError
    stub_replies tool_call(:fake_tools_slow_search, query: "report"), "OK."
    chat = @user.chats.start("Find the report", model: ChatModel.default_for(@user))

    streams = capture_turbo_stream_broadcasts([ chat, :messages ]) { respond(chat) }

    final = streams.reverse.find { it["action"] == "replace" && it["target"] == "messages" }
    rendered = final.to_html.scan(/id="message_(\d+)"/).flatten.map(&:to_i)
    assert_equal chat.messages.reload.where(role: %w[ user assistant ]).ids, rendered
  end

  test "a custom server whose address turned private is left out of the answer, and is never reached" do
    connection = @user.connections.create!(integration_key: "custom", name: "X", url: "https://93.184.216.34/mcp", access_token: "t", status: :connected)
    connection.update_column(:url, "https://10.0.0.5/mcp")
    chat = @user.chats.start("Find the report", model: ChatModel.default_for(@user))

    respond(chat)

    assert chat.idle?
    assert_empty connection_tools(chat).grep(/\Acustom/)
    assert_match "can't be reached right now, so their tools are unavailable: custom#{connection.id}", unreachable_note(chat)
  end

  test "a server that can't be reached is left out of the answer, and the model is told" do
    register_fake_integration :fake_tools, name: "Fake Tools", description: "Test", oauth: false, token: true,
      server: Class.new { def request(*, **) = raise(RubyLLM::ConnectionError, "connection refused") }.new
    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user))

    respond(chat)

    assert chat.reload.idle?
    assert_empty connection_tools(chat)
    assert_match "fake_tools. If a request needs them, say so.", unreachable_note(chat)
    assert_match "Connected tools: Fake Tools (fake_tools).", sent_instructions(chat)
  end

  test "a server that refuses the tool list fails the chat with an explanation" do
    register_fake_integration :fake_tools, name: "Fake Tools", description: "Test", oauth: false, token: true,
      server: Class.new { def request(*, **) = raise(RubyLLM::MCP::Error, "closed") }.new
    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user))

    respond(chat)

    assert chat.reload.failed?
    assert_match "Couldn’t reach one of your connected tools", chat.reply_error
  end

  test "a model that refuses its key keeps the model's message, and the connection stays working" do
    stub_replies RubyLLM::UnauthorizedError.new("Invalid API key", provider: "openai")
    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user))

    respond(chat)

    assert chat.reload.failed?
    assert_match "This model isn’t available right now", chat.reply_error
    assert_not @connection.reload.broken?
  end

  test "a model that refuses its key on an agent's run says what to change for the agent, not for a chat" do
    stub_replies RubyLLM::UnauthorizedError.new("Invalid API key", provider: "openai")
    run = agents(:github_triage).start_run(trigger: :manual)
    run.post "Run"

    respond(run)

    assert_match "Choose another model in the agent’s settings", run.reload.reply_error
    assert_no_match "Start a new chat", run.reply_error
  end

  test "a server that refuses the connection's token while listing tools fails the chat naming the connection, and breaks it" do
    [ RubyLLM::UnauthorizedError.new("mcp.sample.example requires authorization"), RubyLLM::ForbiddenError.new("mcp.sample.example refused the request") ].each do |refusal|
      @connection.update!(broken_at: nil, failure: nil)
      register_fake_integration :fake_tools, name: "Fake Tools", description: "Test", oauth: false, token: true,
        server: Class.new { define_method(:request) { |*, **| raise refusal } }.new
      chat = @user.chats.start("Hello", model: ChatModel.default_for(@user))

      respond(chat)

      assert chat.reload.failed?
      assert_equal "Fake Tools didn’t accept the connection’s access. Check it on the Connections page, and reconnect it if needed.", chat.reply_error
      assert @connection.reload.broken?
      assert_equal "Fake Tools didn’t accept the connection’s access", @connection.failure
    end
  end

  test "a server that refuses the connection's token on a tool call fails the chat naming the connection, and breaks it" do
    fail_tool_calls_in_the_transport_with RubyLLM::UnauthorizedError.new("mcp.sample.example requires authorization")
    stub_replies tool_call(:fake_tools_search_documents, query: "report"), "OK."
    chat = @user.chats.start("Find the report", model: ChatModel.default_for(@user))

    respond(chat)

    assert chat.reload.failed?
    assert_match "Fake Tools didn’t accept the connection’s access. Check it on the Connections page", chat.reply_error
    assert @connection.reload.broken?
  end

  test "once a refused connection breaks, later chats answer without it until it signs in again" do
    register_fake_integration :fake_tools, name: "Fake Tools", description: "Test", oauth: false, token: true,
      server: Class.new { def request(*, **) = raise(RubyLLM::UnauthorizedError.new("mcp.sample.example requires authorization")) }.new
    respond(@user.chats.start("Hello", model: ChatModel.default_for(@user)))

    later = @user.chats.start("Hello", model: ChatModel.default_for(@user))
    respond(later)
    assert later.reload.idle?
    assert_empty connection_tools(later)

    register_fake_integration :fake_tools, name: "Fake Tools", description: "Test", oauth: false, token: true, server: fake_tools
    accept_every_sign_in
    @connection.reload.authorize({})

    chat = @user.chats.start("Hello", model: ChatModel.default_for(@user)).tap { respond(it) }
    assert_includes connection_tools(chat), "fake_tools_search_documents"
  end

  private
    def unreachable_note(chat)
      sent_instructions(chat)[/These MCP servers.*/]
    end

    def fail_tool_calls_in_the_transport_with(error)
      tools = fake_tools
      transport = Class.new do
        define_method(:request) do |message, **options|
          JSON.parse(JSON.generate(message))["method"] == "tools/call" ? raise(error) : tools.request(message, **options)
        end

        def notify(*, **) = nil
        def cancel(*, **) = nil
        def close = nil
      end.new
      register_fake_integration :fake_tools, name: "Fake Tools", description: "Test", oauth: false, token: true, server: transport
    end
end
