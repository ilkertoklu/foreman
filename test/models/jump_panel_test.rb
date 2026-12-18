require "test_helper"

class JumpPanelTest < ActiveSupport::TestCase
  setup do
    @amy = users(:amy_acme)
    @model = ChatModel.default_for(@amy)
    @own = @amy.chats.start("Refund policy", model: @model, permission_mode: "ask")
    @in_project = @amy.chats.start("Budget draft", model: @model, project: projects(:budget), permission_mode: "ask")
  end

  test "all shows projects with their chats, and only chats in no project under the recent ones" do
    jump_panel = JumpPanel.new(@amy, view: "all")

    assert_includes jump_panel.projects, projects(:budget)
    assert_equal [ @in_project ], jump_panel.latest_chats_in(projects(:budget)).to_a
    assert_includes jump_panel.recent_chats, @own
    assert_not_includes jump_panel.recent_chats, @in_project
  end

  test "chats shows every recent chat, a project's too" do
    jump_panel = JumpPanel.new(@amy, view: "chats")

    assert_includes jump_panel.recent_chats, @own
    assert_includes jump_panel.recent_chats, @in_project
  end

  test "a pinned chat sits under the pinned ones only" do
    @in_project.update!(pinned_at: Time.current)
    jump_panel = JumpPanel.new(@amy, view: "all")

    assert_equal [ @in_project ], jump_panel.pinned_chats.to_a
    assert_empty jump_panel.latest_chats_in(projects(:budget))
  end

  test "a project lists its newest chats and counts the rest" do
    (JumpPanel::ROWS_PER_PROJECT + 1).times { @amy.chats.start("Budget #{it}", model: @model, project: projects(:budget)) }
    jump_panel = JumpPanel.new(@amy)

    assert_equal JumpPanel::ROWS_PER_PROJECT, jump_panel.latest_chats_in(projects(:budget)).size
    assert_equal 2, jump_panel.more_chats_in(projects(:budget))
  end

  test "the newest chats of every project are one query" do
    other = accounts(:acme).projects.create!(name: "Marketing", creator: @amy)
    campaign = @amy.chats.start("Campaign", model: @model, project: other)
    jump_panel = JumpPanel.new(@amy)
    jump_panel.projects
    jump_panel.pinned_chats

    assert_queries_count(1) { jump_panel.projects.each { jump_panel.latest_chats_in(it) } }
    assert_equal [ [ @in_project ], [ campaign ] ], [ projects(:budget), other ].map { jump_panel.latest_chats_in(it).to_a }
  end

  test "counting the chats past each project's newest is one query, and its rows ask nothing more to show their actions" do
    other = accounts(:acme).projects.create!(name: "Marketing", creator: @amy)
    @amy.chats.start("Campaign", model: @model, project: other)
    jump_panel = JumpPanel.new(@amy)
    jump_panel.projects.each { jump_panel.latest_chats_in(it) }

    assert_queries_count(1) { jump_panel.projects.each { jump_panel.more_chats_in(it) } }

    project, chat, agent = Project.find(other.id), Chat.find(@in_project.id), Agent.find(agents(:github_triage).id)
    assert_no_queries { [ project.manageable_by?(@amy), chat.editable_by?(@amy), agent.editable_by?(@amy) ] }
  end

  test "an unknown view falls back to all" do
    assert_equal "all", JumpPanel.new(@amy, view: "unknown").view
    assert_equal "agents", JumpPanel.new(@amy, view: "agents").view
  end

  test "agents that ran lately come first, and a project's agents sit under it" do
    agents(:invoices).run_later(trigger: :email, input: "Invoice")
    agents(:github_triage).update!(project: projects(:budget))
    jump_panel = JumpPanel.new(@amy, view: "agents")

    assert_equal agents(:invoices), jump_panel.agents.first
    assert_equal [ agents(:github_triage) ], jump_panel.agents_in(projects(:budget))
  end

  test "a pinned agent sits under the pinned ones only, for whoever pinned it" do
    agents(:github_triage).update!(project: projects(:budget))
    agents(:github_triage).pin_by(@amy)
    jump_panel = JumpPanel.new(@amy)

    assert_equal [ agents(:github_triage) ], jump_panel.pinned_agents.to_a
    assert_not_includes jump_panel.agents, agents(:github_triage)
    assert_empty jump_panel.agents_in(projects(:budget))
    assert_equal 1, @amy.agent_counts_by_project.fetch(projects(:budget).id)
    assert_empty JumpPanel.new(users(:mike_acme)).pinned_agents
  end

  test "a project counts the decisions waiting for you in its chats and in its agents' runs" do
    connect_fake_tools(@amy)
    agents(:github_triage).update!(project: projects(:budget))
    stub_replies tool_call(:fake_tools_create_ticket, title: "New", body: "Note"), "OK."
    respond(@in_project)
    respond(@own)

    assert_equal 1, JumpPanel.new(@amy).decisions_waiting_in(projects(:budget))
    assert_equal 0, JumpPanel.new(users(:mike_acme)).decisions_waiting_in(projects(:budget))
  end

  test "a decision in a teammate's chat with the project's agent counts in the agent's project" do
    agent = agents(:daily_summary)
    agent.update!(connection_ids: [ connect_fake_tools(@amy).id ], project: projects(:budget))
    stub_replies tool_call(:fake_tools_create_ticket, title: "New", body: "Note"), "OK."
    respond(agent.start_conversation("Open ticket", by: users(:mike_acme)))

    jump_panel = JumpPanel.new(@amy)
    assert_equal 1, jump_panel.decisions_waiting_in(projects(:budget))
    assert_equal 0, jump_panel.decisions_waiting_in(projects(:acme_hq))
  end
end
