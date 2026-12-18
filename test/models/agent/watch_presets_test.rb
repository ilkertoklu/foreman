require "test_helper"

class Agent::WatchPresetsTest < ActiveSupport::TestCase
  setup do
    @user = users(:amy_acme)
  end

  test "a preset watches its integration's read tool with ready input" do
    drive = connect_as("google_drive", tool: "search_files", parameters: { query: :string, pageSize: :integer, excludeContentSnippets: :boolean })
    agent = @user.agents.create!(name: "Contracts", instructions: "Summarize", trigger: :watch, watch_preset: "google_drive",
      watch_preset_inputs: { "drive_folder" => " https://drive.google.com/drive/folders/1AbC-d_9?usp=sharing ", "jira_site" => "x" })

    assert_equal [ drive.id, "search_files" ], [ agent.watch_connection_id, agent.watch_tool ]
    assert_equal({ "query" => "parentId = '1AbC-d_9'", "pageSize" => 25, "excludeContentSnippets" => true }, agent.watch_arguments)
    assert_equal({ "drive_folder" => "https://drive.google.com/drive/folders/1AbC-d_9?usp=sharing" }, agent.watch_preset_inputs)
    assert_equal "When a file is added to a Drive folder", agent.watch_summary
  end

  test "inputs the tool doesn't take are left out" do
    connect_as("atlassian", tool: "searchJiraIssuesUsingJql", parameters: { cloudId: :string, jql: :string })
    agent = @user.agents.create!(name: "Issues", instructions: "Sort them", trigger: :watch, watch_preset: "jira", watch_preset_inputs: { "jira_site" => "acme.atlassian.net" })

    assert_equal %w[ cloudId jql ], agent.watch_arguments.keys
  end

  test "saving asks the server for its tools once, and a server that can't list them stops the save instead of watching blind" do
    connect_as("atlassian", tool: "searchJiraIssuesUsingJql", parameters: { cloudId: :string, jql: :string })
    listings = 0
    @server.define_singleton_method(:request) { |message, **options| listings += 1 if JSON.parse(message.to_json)["method"] == "tools/list"; super(message, **options) }

    @user.agents.create!(name: "Issues", instructions: "Sort them", trigger: :watch, watch_preset: "jira", watch_preset_inputs: { "jira_site" => "acme.atlassian.net" })
    assert_equal 1, listings

    @server.define_singleton_method(:request) { |*, **| raise Faraday::ConnectionFailed, "couldn’t connect" }
    agent = @user.agents.new(name: "Issues", instructions: "Sort them", trigger: :watch, watch_preset: "jira", watch_preset_inputs: { "jira_site" => "acme.atlassian.net" })
    assert_not agent.save
    assert_match "couldn’t be checked", agent.errors[:watch_tool].sole
  end

  test "Jira is asked by site, and a project narrows it" do
    connect_as("atlassian", tool: "searchJiraIssuesUsingJql", parameters: { cloudId: :string, jql: :string, maxResults: :integer })
    agent = @user.agents.create!(name: "Jira", instructions: "Summarize", trigger: :watch, watch_preset: "jira",
      watch_preset_inputs: { "jira_site" => "https://acme.atlassian.net/jira/projects", "jira_project" => "support" })

    assert_equal "acme.atlassian.net", agent.watch_arguments["cloudId"]
    assert_equal %(project = "SUPPORT" AND created >= -7d ORDER BY created DESC), agent.watch_arguments["jql"]
  end

  test "GitLab is asked for a project's open merge requests, by path or by pasted link" do
    connect_as("gitlab", tool: "list_merge_requests", parameters: { project_id: :string, target_branch: :string, state: :string, first: :integer })
    agent = @user.agents.create!(name: "MRs", instructions: "Log them in Jira", trigger: :watch, watch_preset: "gitlab_mr",
      watch_preset_inputs: { "gitlab_project" => "https://gitlab.com/acme/subgroup/foreman/-/merge_requests?state=opened", "gitlab_target_branch" => "main" })

    assert_equal "list_merge_requests", agent.watch_tool
    assert_equal({ "project_id" => "acme/subgroup/foreman", "state" => "opened", "first" => 25 }, agent.watch_arguments)
    assert_equal "When a new merge request is opened in GitLab", agent.watch_summary

    agent.update!(watch_preset_inputs: { "gitlab_project" => "acme/foreman.git" })
    assert_equal({ "project_id" => "acme/foreman", "state" => "opened", "first" => 25 }, agent.watch_arguments)
  end

  test "a target branch keeps only the merge requests aimed at it, since GitLab lists them all" do
    merge_requests = [ { id: "gid://gitlab/MergeRequest/1", iid: 1, title: "Shipping", targetBranch: "main" } ]
    connect_as("gitlab", tool: "list_merge_requests", parameters: { project_id: :string, state: :string, first: :integer }) { { nodes: merge_requests, pageInfo: {} }.to_json }
    agent = @user.agents.create!(name: "MRs", instructions: "Log them in Jira", trigger: :watch, watch_preset: "gitlab_mr",
      watch_preset_inputs: { "gitlab_project" => "acme/web", "gitlab_target_branch" => "main" })
    agent.poll

    merge_requests.push({ id: "gid://gitlab/MergeRequest/2", iid: 2, title: "Date filter", targetBranch: "main" },
      { id: "gid://gitlab/MergeRequest/3", iid: 3, title: "Side branch", targetBranch: "develop" })
    assert_difference -> { agent.runs.count }, 1 do
      agent.reload.poll
    end
    assert_match "Date filter", agent.runs.sole.messages.sole.content
  end

  test "GitLab needs its connection and a project path with its group" do
    agent = @user.agents.new(name: "MRs", instructions: "Log them in Jira", trigger: :watch, watch_preset: "gitlab_mr", watch_preset_inputs: { "gitlab_project" => "foreman" })
    assert_not agent.valid?
    assert_includes agent.errors[:watch_preset], "needs GitLab connected first on the Connections page"
    assert_includes agent.errors[:watch_preset], "needs the project path in group/project form"

    connect_as("gitlab", tool: "list_merge_requests")
    agent.assign_attributes(watch_preset_inputs: { "gitlab_project" => "" })
    assert_not agent.valid?
    assert_equal [ "needs “Project path” filled in" ], agent.errors[:watch_preset]
  end

  test "a preset needs its connection and its required inputs" do
    agent = @user.agents.new(name: "Inbox", instructions: "Summarize", trigger: :watch, watch_preset: "gmail")
    assert_not agent.valid?
    assert_match "needs Gmail connected", agent.errors[:watch_preset].first
    assert_empty agent.errors[:watch_connection_id]

    connect_as("google_drive", tool: "search_files")
    agent.assign_attributes(watch_preset: "google_drive", watch_preset_inputs: { "drive_folder" => "a folder" })
    assert_not agent.valid?
    assert_includes agent.errors[:watch_preset], "needs a folder link it can recognize"
  end

  test "a preset that doesn't exist is refused" do
    agent = @user.agents.new(name: "X", instructions: "Y", trigger: :watch, watch_preset: "foo")

    assert_not agent.valid?
    assert_equal [ "is not included in the list" ], agent.errors[:watch_preset]
  end

  test "every preset's integration exists" do
    Agent::WATCH_PRESETS.each_value { assert Integration.find(it[:integration]) }
  end

  test "a blank new agent shows no trigger chosen; one with instructions or saved shows its own" do
    assert_nil Agent.new.preselected_trigger_choice
    assert_equal "manual", Agent.new(instructions: "Summarize.").preselected_trigger_choice
    assert_equal "schedule", agents(:daily_summary).preselected_trigger_choice
  end

  private
    def connect_as(key, tool:, parameters: {}, &answer)
      @server = FakeMCP.new.tool(tool, "Listeler", parameters, read_only: true) { |args| answer ? answer.call(args) : "[]" }
      integration = Integration.find(key)
      register_fake_integration key, name: integration.name, description: "Test", oauth: false, token: true, server: @server
      @user.connections.create!(integration_key: key, access_token: "secret", status: :connected)
    end
end
