require "test_helper"

class ConnectionsControllerTest < ActionDispatch::IntegrationTest
  include OfflineOAuthTestHelper

  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
  end

  test "the catalog shelves each service under its category, the person's own connections marked on their cells" do
    connect_fake_tools(users(:amy_acme))
    connect_fake_tools(users(:mike_acme))

    get connections_path

    assert_response :success
    assert_select "#integrations .settings__count", "1 connected"
    assert_equal [ "Files", "Email and calendar", "Chat", "Projects and docs", "CRM", "Other" ], css_select(".services__label").map(&:text)
    assert_equal [ "GitHub", "GitLab", "Jira and Confluence" ], css_select("[aria-labelledby=category_projects_and_docs] .service__name").map(&:text)
    assert_equal [ "HubSpot" ], css_select("[aria-labelledby=category_crm] .service__name").map(&:text)
    assert_equal [ "Google Drive", "OneDrive", "SharePoint" ], css_select("[aria-labelledby=category_files] .service__name").map(&:text)
    assert_select "#integration_fake_tools .settings__flag--on", "Connected"
    assert_select "#integration_fake_tools ##{ActionView::RecordIdentifier.dom_id(users(:amy_acme).connections.sole)}_fake_tools"
    assert_select "#integrations .settings__flag--on", count: 1
  end

  test "an MCP server is counted among the servers, not the services" do
    users(:amy_acme).connections.create!(integration_key: "custom", name: "Support", url: "https://93.184.216.34/mcp", access_token: "t", status: :connected)

    get connections_path

    assert_select "#integrations .settings__count", "0 connected"
    assert_select "#mcp_servers .settings__count", "1 server"
    assert_select "#mcp_servers .settings__row", count: 1
  end

  test "a service with its own sign-in opens a dialog that says what comes next before leaving" do
    with_oauth_apps(:google) { get connections_path }

    assert_select "#integration_gmail form[action=?]", connections_path(integration: "gmail") do
      assert_select "button[type=button][aria-haspopup=dialog]", "Connect"
      assert_select "dialog h2", "Connect Gmail"
      assert_select "dialog .connect__label", "Next · Google sign-in page"
      assert_select "dialog .connect__asks li", 3
      assert_select "dialog .connect__next", /Check every box/
      assert_select "dialog .connect__promises li", 4
      assert_select "dialog button[type=submit]", "Continue"
    end
    assert_select "#integration_jira_and_confluence dialog .connect__next", /Atlassian sign-in page.*Sign in and give permission, then you’ll come back to Foreman/m
  end

  test "Microsoft 365 is offered as Outlook, OneDrive, SharePoint and Teams, one connection behind them all" do
    users(:amy_acme).connections.create!(integration_key: "microsoft", status: :connected, signed_in_as: "amy@acme.example")

    with_oauth_apps(:microsoft) { get connections_path }

    %w[ outlook onedrive sharepoint teams ].each do |service|
      assert_select "#integration_#{service} .settings__flag--on", "Connected"
      assert_select "#integration_#{service} .service__who", "Connected account: amy@acme.example"
      assert_select "#integration_#{service} .service__account", /Comes with the Microsoft 365 connection/
    end
    assert_select "#integration_outlook form[data-turbo-confirm*=?]", "Outlook, OneDrive, SharePoint, and Teams will all be disconnected."
  end

  test "the form for adding an MCP server opens in place under the servers" do
    get connections_path

    assert_select "#add_mcp_server", count: 0
    assert_select "#mcp_servers a[href=?]", connections_path(form: "mcp_server", anchor: "add_mcp_server"), text: "Add server"

    get connections_path(form: "mcp_server")

    assert_select "#mcp_servers form#add_mcp_server[action=?]", connections_path(integration: "custom", anchor: "add_mcp_server") do
      assert_select "h3", "New MCP server"
      assert_select ".settings__field input[name=?]", "connection[name]"
      assert_select ".settings__field input[name=?][type=url]", "connection[url]"
      assert_select ".settings__field input[name=?][type=password]", "connection[access_token]"
      assert_select ".settings__footer a[href=?]", connections_path(anchor: "mcp_servers"), "Cancel"
      assert_select ".settings__footer input[type=submit][value=?]", "Add server"
    end
  end

  test "a service that takes a token asks for it in its own cell" do
    connect_fake_tools(users(:mike_acme))

    get connections_path

    assert_select "details#integration_fake_tools:not([open])"

    get connections_path(service: "fake_tools")

    assert_select "details#integration_fake_tools[open] form[action=?]", connections_path(integration: "fake_tools", anchor: "integration_fake_tools") do
      assert_select "input[type=password][name=?]", "connection[access_token]"
      assert_select "input[type=submit][value=Connect]"
    end
  end

  test "connecting with a token checks the server first" do
    register_fake_integration :fake_tools, name: "Fake Tools", description: "Test", oauth: false, token: true, server: fake_tools

    post connections_path(integration: "fake_tools"), params: { connection: { access_token: "ghp_123" } }

    assert_redirected_to connections_path
    assert users(:amy_acme).connections.sole.connected?
  end

  test "a token the server rejects is not saved" do
    register_fake_integration :broken, name: "Broken", description: "Test", oauth: false, token: true,
      server: Class.new { def request(*, **) = raise(RubyLLM::MCP::Error, "401") }.new

    post connections_path(integration: "broken"), params: { connection: { access_token: "wrong" } }

    assert_response :unprocessable_content
    assert_select "details#integration_broken[open] .alert--destructive .alert__title", "Couldn’t connect"
    assert_select "#integration_broken .alert--destructive", /Couldn’t reach the Broken server/
    assert_empty users(:amy_acme).connections
  end

  test "a private custom server is refused" do
    post connections_path(integration: "custom"), params: { connection: { name: "Internal network", url: "https://10.0.0.5/mcp" } }

    assert_response :unprocessable_content
    assert_select "#add_mcp_server #connection_url[aria-invalid=true][aria-describedby=?]", "connection_url_error"
    assert_select "#connection_url_error"
    assert_empty users(:amy_acme).connections
  end

  test "removing" do
    connection = connect_fake_tools(users(:amy_acme))

    delete connection_path(connection)
    assert_not Connection.exists?(connection.id)
  end

  test "a connection has no switch that lets changes run unasked" do
    connect_fake_tools(users(:amy_acme))

    get connections_path

    assert_select "#integration_fake_tools input[type=checkbox]", 0
    assert_no_match(/without approval|always allow/i, response.body)
  end

  test "a custom MCP server is listed under the servers, not offered among the tools" do
    server = users(:amy_acme).connections.create!(integration_key: "custom", name: "Accounting", url: "https://93.184.216.34/mcp", access_token: "secret", status: :connected)

    get connections_path

    assert_select "#mcp_servers ##{ActionView::RecordIdentifier.dom_id(server)}", %r{https://93\.184\.216\.34/mcp}
    assert_select "#integrations .settings__flag--on", count: 0
    assert_select ".service__name", text: "Custom MCP server", count: 0
  end

  test "without a server the servers section says so" do
    get connections_path

    assert_select "#mcp_servers .settings__empty", /No MCP servers yet/
  end

  test "a service that isn't open yet keeps its cell and says so instead of offering to connect" do
    get connections_path

    assert_select "#integration_outlook .settings__flag", "Not available yet"
    assert_select "#integration_outlook form", count: 0
  end

  test "HubSpot opens once its MCP connector is set, and its dialog lists what HubSpot will ask" do
    with_oauth_apps(:hubspot) { get connections_path }

    assert_select "#integration_hubspot form[action=?]", connections_path(integration: "hubspot") do
      assert_select "dialog h2", "Connect HubSpot"
      assert_select "dialog .connect__label", "Next · HubSpot sign-in page"
      assert_select "dialog .connect__asks li", 3
      assert_select "dialog .connect__note", "Once you accept, you’ll come back to Foreman."
    end
  end

  test "other people's connections are not found" do
    connection = connect_fake_tools(users(:mike_acme))

    delete connection_path(connection)
    assert_response :not_found
  end

  test "a sign-in that can't start drops the new connection and goes back where it was asked" do
    connect_unreachable(:offline, "Offline") do
      assert_no_difference -> { users(:amy_acme).connections.count } do
        post connections_path(integration: "offline", return_to: new_chat_path)
      end

      assert_redirected_to new_chat_path
      assert_equal "Offline couldn’t connect. Try again in a few minutes.", flash[:alert]
    end
  end

  test "too many attempts in a minute are turned back to the connections page" do
    10.times { post connections_path(integration: "github", connection: { access_token: "" }) }

    post connections_path(integration: "github", connection: { access_token: "" })

    assert_redirected_to connections_path
    assert_equal "That’s too many tries at connecting. Try again in a minute.", flash[:alert]
  end
end
