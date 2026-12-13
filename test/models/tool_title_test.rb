require "test_helper"

class ToolTitleTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  class ServerTitledOnlyByItsListing < SimpleDelegator
    def title_of(_name) = nil
  end

  setup { @user = users(:amy_acme) }

  test "a tool's name reads as a sentence, with products and acronyms in their own case" do
    assert_equal "Search issues", ToolTitle.readable("search_issues")
    assert_equal "Search repositories", ToolTitle.readable("search_repositories")
    assert_equal "Add comment to Jira issue", ToolTitle.readable("addCommentToJiraIssue")
    assert_equal "Search Jira issues using JQL", ToolTitle.readable("searchJiraIssuesUsingJql")
    assert_equal "HubSpot update page", ToolTitle.readable("hubspot-update-page")
    assert_equal "Download", ToolTitle.readable("download")
  end

  test "an input's name reads as a field label, or not at all when it is an opaque code" do
    assert_equal "Due on", ToolTitle.field("due_on")
    assert_equal "Assignee ID", ToolTitle.field("assignee_id")
    assert_equal "Max results", ToolTitle.field("maxResults")
    assert_equal "From", ToolTitle.field("from")
    assert_nil ToolTitle.field("customfield_10020")
  end

  test "a one-word action reads capitalized, and anything else stays as it is" do
    assert_equal "Create", ToolTitle.action("create")
    assert_nil ToolTitle.action("submit_pending")
  end

  test "a tool reads from its name unless its server gave it a title" do
    assert_equal "Search issues", Integration.find(:github).tool_title("search_issues")
    assert_equal "Delete repository label", Integration.find(:github).tool_title("delete_repository_label")
    assert_equal "List the issue types", Integration.find(:github).tool_title("list_issue_types", server_title: "List the issue types")
  end

  test "a custom server's own title names its tool once its tools are listed" do
    connection = connect_custom FakeMCP.new.tool("find_customer", "Finds a customer.", { name: :string }, title: "Look up a customer", read_only: true) { "Evergreen Textiles" }
    assert_equal "Find customer", connection.tool_title("custom#{connection.id}_find_customer")

    connection.mcp.tools

    assert_equal({ "find_customer" => "Look up a customer" }, connection.reload.tool_titles)
    assert_equal "Look up a customer", connection.tool_title("custom#{connection.id}_find_customer")
  end

  test "a tool its server gives no title reads from its name" do
    connection = connect_custom FakeMCP.new.tool("find_customer", "Finds a customer.", { name: :string }, read_only: true) { "Evergreen Textiles" }

    connection.mcp.tools

    assert_empty connection.reload.tool_titles
    assert_equal "Find customer", connection.tool_title("custom#{connection.id}_find_customer")
  end

  test "a built-in server's titles are kept too" do
    register_fake_integration :github, name: "GitHub", description: "Test", oauth: false, token: true,
      server: FakeMCP.new.tool("list_issue_types", "Issue types.", title: "List issue types", read_only: true) { "Bug" }
    connection = @user.connections.create!(integration_key: "github", access_token: "secret", status: :connected)

    connection.mcp.tools

    assert_equal({ "list_issue_types" => "List issue types" }, connection.reload.tool_titles)
  end

  test "a title among the annotations counts when the top one is missing" do
    assert_equal "Look up a customer", Integration.server_title({ "title" => "Look up a customer", "annotations" => { "title" => "Find customer" } })
    assert_equal "Find customer", Integration.server_title({ "title" => " ", "annotations" => { "title" => "Find customer" } })
    assert_nil Integration.server_title({ "title" => 42 })
  end

  test "a chat's approval card, labels and run card show the server's title" do
    server = FakeMCP.new.tool("close_case", "Closes a case.", { id: :string }, title: "Close the case", destructive: false) { "Closed" }
    connection = connect_custom server
    chat = @user.chats.start("Close the case", model: ChatModel.default_for(@user), permission_mode: "ask")
    stub_replies tool_call("custom#{connection.id}_close_case", id: "7"), "OK."

    streams = capture_turbo_stream_broadcasts([ chat, :messages, @user ]) { respond(chat) }
    page = Nokogiri::HTML5.fragment(streams.reverse.find { it["action"] == "replace" && it["target"] == "messages" }.to_html)
    tool_call = chat.undecided_tool_calls.sole

    assert_equal "Close the case", page.at_css(".approval__request").text
    assert_equal "Allow for this chat: Close the case", page.at_css(".approval__allow button").text
    assert_equal "Support Server · Close the case", chat.tool_label(tool_call.name)
    assert_equal [ "Support Server · Close the case" ], Chat::Timeline.of(chat).decisions.map(&:label)
  end

  test "a chat's tool line and an agent's watch list show the server's title" do
    server = FakeMCP.new.tool("find_customer", "Finds a customer.", { name: :string }, title: "Look up a customer", read_only: true) { "Evergreen Textiles" }
    connection = connect_custom server
    chat = @user.chats.start("Find Evergreen", model: ChatModel.default_for(@user))
    stub_replies tool_call("custom#{connection.id}_find_customer", name: "Evergreen"), "Evergreen Textiles."

    streams = capture_turbo_stream_broadcasts([ chat, :messages ]) { respond(chat) }

    assert_match %r{Support Server</span>.*Look up a customer}m, streams.find { it["method"] == "morph" && it.to_html.include?("tool-") }.to_html
    tool = connection.reload.mcp.tools.sole
    assert_equal "Look up a customer (inputs: name)", ApplicationController.helpers.watch_tool_label(connection, tool)
  end

  private
    def connect_custom(server)
      register_fake_integration :custom, name: "Custom MCP server", description: "Test", oauth: false, token: true, server: ServerTitledOnlyByItsListing.new(server)
      @user.connections.create!(integration_key: "custom", name: "Support Server", url: "https://93.184.216.34/mcp", access_token: "secret", status: :connected)
    end
end
