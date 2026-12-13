require "test_helper"

class Chat::CapabilitiesTest < ActiveSupport::TestCase
  setup do
    @user = users(:amy_acme)
    @user.account.update!(web_search_enabled: true)
  end

  test "a chat with web search on searches when the account allows it" do
    chat = start("How many dollars is a euro?").tap { respond(it) }

    assert_equal [ { name: :web_search, options: {} } ], llm(chat).provider_tools
    assert_match "Search the web", sent_instructions(chat)
  end

  test "a chat answers without searching until the person turns web search on" do
    chat = @user.chats.start("How many dollars is a euro?", model: ChatModel.default_for(@user))
    respond(chat)
    assert_empty llm(chat).provider_tools
    assert_no_match "Search the web", sent_instructions(chat)

    chat.post "And the pound?", web_search: "1"
    respond(chat)
    assert_equal 1, llm(chat).provider_tools.size
  end

  test "an account that doesn't allow web search never searches, but still reads the pages it's given" do
    @user.account.update!(web_search_enabled: false)
    chat = start("How many dollars is a euro?").tap { respond(it) }

    assert_empty llm(chat).provider_tools
    assert_no_match "Search the web", sent_instructions(chat)
    assert_includes offered_tools(chat), "read_web_page"
  end

  test "an agent's run searches only when the agent is set to and the account allows it" do
    agent = agents(:daily_summary)
    run = agent.run_later.tap { respond(it) }
    assert_empty llm(run).provider_tools

    agent.update!(web_search: true)
    run = agent.run_later.tap { respond(it) }
    assert_equal 1, llm(run).provider_tools.size

    @user.account.update!(web_search_enabled: false)
    run = agent.reload.run_later.tap { respond(it) }
    assert_empty llm(run).provider_tools
  end

  test "a model whose provider has no search price answers without searching" do
    with_web_search_prices({}) do
      chat = start("How many dollars is a euro?").tap { respond(it) }

      assert_empty llm(chat).provider_tools
    end
  end

  test "free models don't search" do
    assert_not ChatModel.new(id: "fake-model", provider: "fake", name: "Free", free: true).web_search?
    assert ChatModel.new(id: "fake-model", provider: "fake", name: "Paid").web_search?
  end

  test "a search costs its provider's price in credits" do
    assert_equal 1, ChatModel.new(id: "fake-model", provider: "fake", name: "Paid").web_search_credits
    assert_nil ChatModel.new(id: "fake-model", provider: "fake", name: "Free", free: true).web_search_credits
  end

  test "answering again in the same chat asks for the search tool once" do
    chat = start("How many dollars is a euro?")
    respond(chat)
    chat.post "And the pound?"
    respond(chat)

    assert_equal 1, llm(chat).provider_tools.size
  end

  test "the pages a search cited become the answer's sources, ahead of tool links" do
    stub_replies reply_with("It’s 1.08 dollars today.", searches: 1, citations: [
      { url: "https://www.ecb.europa.eu/rates", title: "ECB Exchange Rates" },
      { url: "https://www.ecb.europa.eu/rates", title: "ECB Exchange Rates" }
    ])
    chat = start("How many dollars is a euro?")
    respond(chat)

    answer = chat.messages.order(:id).last
    assert_equal [ Message::Source.new(url: "https://www.ecb.europa.eu/rates", title: "ECB Exchange Rates", from: "web") ], answer.sources
  end

  test "an answer that a question joined right after keeps its own sources" do
    stub_replies reply_with("It’s 1.08 dollars today.", searches: 1, citations: [ { url: "https://www.ecb.europa.eu/rates", title: "ECB" } ]),
      reply_with("It’s 1.27 dollars today.", searches: 1, citations: [ { url: "https://www.ecb.europa.eu/pound", title: "ECB Pound" } ])
    while_answering { @chat.post "Euro?" }
    @chat = start("How many dollars is a euro?")
    respond(@chat)

    assert_equal [ %w[ https://www.ecb.europa.eu/rates ], %w[ https://www.ecb.europa.eu/pound ] ], @chat.messages.answers.order(:id).map { it.sources.map(&:url) }
  end

  test "a search shows on its answer and is charged even when the answer cites none of the pages it found" do
    stub_replies reply_with("It’s 1.08 dollars today.", searches: 2, pages_found: %w[ https://www.ecb.europa.eu/rates ], cost: 0)
    chat = start("How many dollars is a euro?")
    respond(chat)
    @user.account.charge_usage

    assert_equal 2, @user.account.credit_charges.sole.amount
    line = Chat::ToolActivity::Turns.new(chat).answered_by(chat.messages.answers.last).lines.sole
    assert_equal [ "Web", 2, false ], [ line.name, line.searched, line.nothing_found? ]
  end

  test "a search that found no pages says so" do
    stub_replies reply_with("I couldn’t find it.", searches: 1)
    chat = start("How many dollars is a euro?")
    respond(chat)

    line = Chat::ToolActivity::Turns.new(chat).answered_by(chat.messages.answers.last).lines.sole
    assert_equal [ "Web", 1, true ], [ line.name, line.searched, line.nothing_found? ]
  end

  test "only web addresses become sources" do
    stub_replies reply_with("OK.", searches: 1, citations: [
      { url: "javascript:alert(1)", title: "Bad" },
      { url: "https://www.ecb.europa.eu/rates", title: "ECB" }
    ])
    chat = start("How many dollars is a euro?")
    respond(chat)

    assert_equal [ "https://www.ecb.europa.eu/rates" ], chat.messages.order(:id).last.sources.map(&:url)
  end

  private
    def start(content)
      @user.chats.start(content, model: ChatModel.default_for(@user), web_search: true)
    end

    def with_web_search_prices(prices)
      original = Rails.configuration.x.web_search_prices
      Rails.configuration.x.web_search_prices = prices
      yield
    ensure
      Rails.configuration.x.web_search_prices = original
    end
end
