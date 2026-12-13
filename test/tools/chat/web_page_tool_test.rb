require "test_helper"

class Chat::WebPageToolTest < ActiveSupport::TestCase
  setup do
    @tool = Chat::WebPageTool.new
  end

  def read(url)
    @tool.call(url: url)
  rescue => error
    @tool.rescue_with_handler(error)
  end

  test "reads a page's text with its title as the source" do
    @stubs.get("https://www.sample.example/refunds") { [ 200, { "Content-Type" => "text/html; charset=utf-8" }, "<html><head><title>Refund Terms</title><script>x()</script></head><body><h1>Refunds</h1><p>Products can be returned within 14 days.</p></body></html>" ] }

    text = read("https://www.sample.example/refunds")

    assert_match "Source: [Refund Terms](https://www.sample.example/refunds)", text
    assert_match "Products can be returned within 14 days.", text
    assert_no_match "x()", text
  end

  test "reads a long page whole, for the chat to keep among its files" do
    page = "<html><body>#{"<p>A line of the October sales report.</p>" * 3_000}<p>Last line: total $1,250,000.</p></body></html>"
    @stubs.get("https://reports.sample.example/october") { [ 200, { "Content-Type" => "text/html" }, page ] }

    text = read("https://reports.sample.example/october")

    assert_operator text.size, :>, 60_000
    assert text.end_with?("Last line: total $1,250,000.")
  end

  test "follows a few redirects and reads plain text" do
    @stubs.get("https://sample.example/") { [ 301, { "Location" => "https://www.sample.example/notes.txt" }, "" ] }
    @stubs.get("https://www.sample.example/notes.txt") { [ 200, { "Content-Type" => "text/plain" }, "Hello world" ] }

    assert_match "Hello world", read("https://sample.example/")
  end

  test "refuses plain http, private addresses, binaries and errors" do
    assert_match "https://", read("http://www.sample.example/")[:error]
    assert_match "https://", read("https://127.0.0.1/admin")[:error]
    assert_match "https://", read("https://169.254.169.254/latest/meta-data")[:error]

    @stubs.get("https://www.sample.example/setup.exe") { [ 200, { "Content-Type" => "application/octet-stream" }, "MZ" ] }
    assert_match "readable page", read("https://www.sample.example/setup.exe")[:error]

    @stubs.get("https://www.sample.example/missing") { [ 404, { "Content-Type" => "text/html" }, "" ] }
    assert_match "404", read("https://www.sample.example/missing")[:error]
  end

  test "an online PDF the reader can't make sense of is called unreadable" do
    @stubs.get("https://www.sample.example/report.pdf") { [ 200, { "Content-Type" => "application/pdf" }, file_fixture("refund.pdf").binread.first(300) ] }

    assert_equal "Couldn’t read the page; the file may be damaged or password-protected", read("https://www.sample.example/report.pdf")[:error]
  end

  test "an online PDF the machine couldn't read just now isn't called broken" do
    @stubs.get("https://www.sample.example/report.pdf") { [ 200, { "Content-Type" => "application/pdf" }, file_fixture("refund.pdf").binread ] }

    stub_const(FileText::Pdf, :SCRIPT, %($stdout.sync = true; puts "ready"; Process.kill(:KILL, $$))) do
      assert_equal "Couldn’t read the page right now; the page is fine, so try again in a moment", read("https://www.sample.example/report.pdf")[:error]
    end
    assert_match "Refunds are accepted within 14 days of delivery.", read("https://www.sample.example/report.pdf")
  end

  test "a redirect into the network is refused" do
    @stubs.get("https://www.sample.example/internal") { [ 302, { "Location" => "https://10.0.0.5/" }, "" ] }

    assert_match "https://", read("https://www.sample.example/internal")[:error]
  end

  test "each hop is fetched from the address its name was checked at, so a name can't turn private in between" do
    fetched_from = []
    @stubs.get("https://sample.example/") { fetched_from << @stubs.ipaddr; [ 301, { "Location" => "https://www.sample.example/notes.txt" }, "" ] }
    @stubs.get("https://www.sample.example/notes.txt") { fetched_from << @stubs.ipaddr; [ 200, { "Content-Type" => "text/plain" }, "Hello" ] }

    assert_match "Hello", read("https://sample.example/")
    assert_equal [ NameResolutionTestHelper::PUBLIC_ADDRESS_OF_SAMPLE_SITES ] * 2, fetched_from
  end

  test "a name that points into the network is refused before anything is fetched" do
    resolving_every_name_to("10.0.0.5") { assert_match "https://", read("https://www.sample.example/")[:error] }
  end

  test "a page the model reads becomes a source of its answer" do
    @stubs.get("https://www.sample.example/refunds") { [ 200, { "Content-Type" => "text/html" }, "<title>Refund Terms</title><p>14 days.</p>" ] }
    user = users(:amy_acme)
    chat = user.chats.start("Summarize https://www.sample.example/refunds", model: ChatModel.default_for(user))
    stub_replies tool_call(:read_web_page, url: "https://www.sample.example/refunds"), "The refund window is 14 days."

    respond(chat)

    answer = chat.messages.where(role: "assistant").last
    assert_equal [ "https://www.sample.example/refunds" ], answer.sources.map(&:url)
    assert_equal "Refund Terms", answer.sources.sole.title
    line = Chat::ToolActivity::Turns.new(chat).working_on(chat.tool_calls.sole.message).lines.sole
    assert_equal [ "Web", 1 ], [ line.name, line.read ]
  end
end
