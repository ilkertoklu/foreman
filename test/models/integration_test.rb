require "test_helper"

class IntegrationTest < ActiveSupport::TestCase
  test "a connection names the apps it reaches, or just itself" do
    assert_equal %w[ Outlook OneDrive SharePoint Teams ], Integration.find(:microsoft).services
    assert_equal %w[ Jira Confluence ], Integration.find(:atlassian).services
    assert_equal [ "GitHub" ], Integration.find(:github).services
  end

  test "GitLab is offered and connects through its own OAuth registration" do
    gitlab = Integration.find("gitlab")

    assert gitlab.available?
    assert gitlab.oauth_ready?
    assert_not gitlab.needs_form?
    assert_equal "https://gitlab.com/api/v4/mcp", gitlab.url
    assert_includes Integration.all.map(&:name), "GitLab"
  end

  test "HubSpot is offered once its MCP connector's client ID and secret are set, and signs in with them" do
    stub_oauth_apps :hubspot
    hubspot = Integration.find(:hubspot)

    assert hubspot.available?
    assert_not hubspot.needs_form?
    assert_equal({ client_id: "connector-id", client_secret: "connector-secret" }, hubspot.client_credentials)
    assert_equal "https://mcp.hubspot.com/", hubspot.url
  end

  test "a GitLab connection with a pasted token sends it as a bearer token instead of starting OAuth" do
    with_token = users(:amy_acme).connections.new(integration_key: "gitlab", access_token: "glpat-fine-grained")
    without = users(:amy_acme).connections.new(integration_key: "gitlab")

    assert_not with_token.uses_oauth?
    assert without.uses_oauth?
  end

  test "Duo's merge request appears once a session starts, then keeps its key from one poll to the next" do
    connect_fake_gitlab_tools
    polls = -> { Agent::WatchedItems.new(@tools["list_merge_requests"].call(project_id: "corp/store", state: "opened")).to_a }
    assert_empty polls.call

    @tools["start_duo_session"].call(project_id: "corp/store", goal: "Issue #101")
    first, second = 2.times.map { polls.call }

    assert_equal [ "id:gid://gitlab/MergeRequest/7007" ], first.map(&:key)
    assert_equal first.map(&:key), second.map(&:key)
    assert_match "101-order-date-filter", first.first.text
  end

  test "opening an issue from an agent waits for approval, listing merge requests does not" do
    connect_fake_gitlab_tools
    agent = agents(:daily_summary)
    agent.update!(connection_ids: [ @connection.id ])
    stub_replies tool_call(:gitlab_list_merge_requests, project_id: "corp/store"),
      tool_call(:gitlab_save_work_item, project_id: "corp/store", title: "SUPPORT-12: Date filter"),
      "OK."

    run = agent.run_later
    respond(run)

    assert run.reload.waiting_for_approval?
    assert_equal %w[ list_merge_requests ], fake_gitlab.calls.map { it[:name] }
  end

  private
    def connect_fake_gitlab_tools
      @user = users(:amy_acme)
      @connection = connect_fake_gitlab(@user)
      @tools = @connection.mcp.tools.index_by(&:server_name)
    end
end
