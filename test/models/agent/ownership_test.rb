require "test_helper"

class Agent::OwnershipTest < ActiveSupport::TestCase
  include ActionCable::TestHelper

  setup do
    @mike, @amy = users(:mike_acme), users(:amy_acme)
  end

  test "a handed-over agent uses the successor's connections and names the tools they haven't connected" do
    connect_fake_tools(@mike)
    @mike.connections.create!(integration_key: "hubspot", access_token: "h", status: :connected)
    agent = @mike.agents.create!(name: "Summary", instructions: "Summarize", connection_ids: @mike.connections.ids)
    amys = @amy.connections.create!(integration_key: "fake_tools", access_token: "a", status: :connected)

    assert_equal [ "HubSpot" ], agent.hand_to(@amy)
    assert_equal [ @amy, [ amys.id ] ], [ agent.reload.creator, agent.connection_ids ]
  end

  test "a watch moves to the successor's connection to the same tool" do
    mikes = connect_fake_tools(@mike)
    agent = @mike.agents.create!(name: "Tickets", instructions: "Reply", trigger: :watch, watch_connection_id: mikes.id.to_s, watch_tool: "list_tickets")
    amys = @amy.connections.create!(integration_key: "fake_tools", access_token: "a", status: :connected)

    agent.hand_to(@amy)
    assert_equal amys.id, agent.reload.watch_connection_id
  end

  test "everyone who sees the project reads a shared agent's runs, its Teams conversations and the chats people have with it" do
    share_the_daily_summary_in_the_budget_project
    run = @agent.run_later
    teams_conversation = @agent.start_run(trigger: :teams_mention)
    chat = @agent.start_conversation("What’s open today?", by: @amy)

    [ run, teams_conversation, chat ].each do |read|
      assert read.accessible_to?(@mike), read.title
      assert_includes Chat.accessible_to(@mike), read
      assert_not read.editable_by?(@mike)
    end
    assert @agent.runs_visible_to?(@mike)
    assert_includes @agent.run_followers, @mike
  end

  test "reading is all a teammate does: what a run waits on stays with the agent's approvers" do
    share_the_daily_summary_in_the_budget_project
    approver, teammate = users(:dana_globex, :zoe_globex)
    agents(:support_tickets).update!(project: projects(:globex_hq))
    run = chats(:support_tickets_run)

    assert run.accessible_to?(teammate)
    assert_not teammate.decides_in?(run)
    assert_not Chat::Timeline.of(run).awaiting_decision_from?(teammate)
    assert_not_includes teammate.decidable_chats, run
    assert_empty teammate.pending_decisions
    assert_includes approver.pending_decisions, ruby_llm_tool_calls(:support_tickets_run)
  end

  test "a run that waits on no one still tells its approver the decision is theirs and a reader that it asks first" do
    share_the_daily_summary_in_the_budget_project
    cards = [ @amy, @mike ].index_with do |follower|
      capture_turbo_stream_broadcasts([ @agent, :runs, follower ]) { @agent.run_later.broadcast_run }.select { it.at_css(".run-card") }
    end

    assert_equal "Your call", cards[@amy].last.css(".run-stage:nth-child(2) .run-stage__title").text
    assert_equal "Asks first", cards[@mike].last.css(".run-stage:nth-child(2) .run-stage__title").text
  end

  test "people who don't see the project, guests and other accounts read none of it" do
    share_the_daily_summary_in_the_budget_project
    projects(:budget).update!(creator: @amy, all_access: false)
    run = @agent.run_later
    chat = @agent.start_conversation("Hello", by: @amy)

    [ @mike, @guest, users(:zoe_globex) ].each do |outsider|
      assert_not run.accessible_to?(outsider), outsider.name
      assert_not chat.accessible_to?(outsider), outsider.name
      assert_not @agent.runs_visible_to?(outsider), outsider.name
      assert_not_includes @agent.run_followers, outsider
    end

    projects(:budget).accesses.create!(user: @mike)

    assert run.accessible_to?(@mike)
    assert chat.accessible_to?(@mike)
    assert @agent.runs_visible_to?(@mike)
  end

  test "the owner reads a shared agent's runs in any project of the account" do
    share_the_daily_summary_in_the_budget_project
    agent = @mike.agents.create!(name: "Budget", instructions: "Summarize.", model: "fake:fake-model",
      project: @mike.projects.create!(name: "Hidden", all_access: false))
    run = agent.run_later

    assert run.accessible_to?(@amy)
    assert agent.runs_visible_to?(@amy)
  end

  test "a personal agent's runs and chats stay with its creator and approvers" do
    share_the_daily_summary_in_the_budget_project
    @agent.update!(project: nil)
    run = @agent.run_later
    chat = @agent.start_conversation("Hello", by: @amy)

    assert_not run.accessible_to?(@mike)
    assert_not chat.accessible_to?(@mike)
    assert_not @agent.runs_visible_to?(@mike)
    assert_equal [ @amy ], @agent.run_followers
  end

  test "searching and recalling chats find a shared agent's conversations, and the assistant still leaves its runs out" do
    share_the_daily_summary_in_the_budget_project
    chat = @agent.start_conversation("How many days do people have to return things?", by: @amy)
    chat.messages.create!(role: "assistant", content: "Products can be returned within 14 days.")
    run = @agent.run_later
    run.messages.create!(role: "assistant", content: "I wrote today’s returns summary.")
    asking = @mike.chats.start("What was the return policy?", model: ChatModel.default_for(@mike))

    assert_includes Chat.search("returned", by: @mike).map(&:chat), chat
    assert_includes asking.recallable_chats, chat
    assert_not_includes asking.recallable_chats, run
    assert_includes Chat::ReadChatTool.new(asking).call(chat_id: chat.id).to_s, "returned within 14 days"
  end

  test "a conversation moved into a project someone isn't invited to closes to them, even though they share the agent" do
    share_the_daily_summary_in_the_budget_project
    chat = @agent.start_conversation("How many days do people have to return things?", by: @amy)
    chat.messages.create!(role: "assistant", content: "Products can be returned within 14 days.")
    invite_only = @amy.projects.create!(name: "Hidden", all_access: false)

    assert_broadcasts "action_cable/#{identities(:mike).to_gid_param}", 1 do
      assert_no_broadcasts "action_cable/#{identities(:amy).to_gid_param}" do
        chat.move_to(invite_only)
      end
    end
    assert_not chat.accessible_to?(@mike)
    assert_not_includes Chat.search("returned", by: @mike).map(&:chat), chat
    assert chat.accessible_to?(@amy)

    invite_only.accesses.create!(user: @mike)

    assert chat.accessible_to?(@mike)

    assert_broadcasts "action_cable/#{identities(:mike).to_gid_param}", 1 do
      chat.move_to(@amy.projects.create!(name: "More hidden", all_access: false))
    end
    assert_not chat.accessible_to?(@mike)
  end

  test "moving a chat no one else could read into a project reconnects no one" do
    share_the_daily_summary_in_the_budget_project
    chat = @amy.chats.start("Draft", model: ChatModel.default_for(@amy))

    assert_no_broadcasts "action_cable/#{identities(:mike).to_gid_param}" do
      chat.move_to(projects(:budget))
    end
    assert chat.accessible_to?(@mike)
  end

  test "once the agent leaves the project, its readers lose it and their open pages reconnect" do
    share_the_daily_summary_in_the_budget_project
    run = @agent.run_later

    assert_broadcasts "action_cable/#{identities(:mike).to_gid_param}", 1 do
      assert_no_broadcasts "action_cable/#{identities(:amy).to_gid_param}" do
        @agent.update!(project: nil)
      end
    end
    assert_not run.accessible_to?(@mike)
    assert_not @agent.runs_visible_to?(@mike)
  end

  test "only the creator and whoever sees the agent's project can reach it" do
    agent = agents(:daily_summary)

    assert agent.accessible_to?(@amy)
    assert_includes Agent.accessible_to(@amy), agent
    assert_not agent.accessible_to?(@mike)
    assert_empty Agent.accessible_to(@mike).where(id: agent)

    agent.update!(project: projects(:budget))

    assert agent.accessible_to?(@mike)
    assert_includes Agent.accessible_to(@mike), agent
    assert_not agent.accessible_to?(users(:zoe_globex))
    assert_empty Agent.accessible_to(users(:zoe_globex)).where(id: agent)

    projects(:budget).update!(creator: @amy, all_access: false)
    assert_not agent.accessible_to?(@mike)

    projects(:budget).accesses.create!(user: @mike)
    assert agent.accessible_to?(@mike)

    agent.update!(project: nil)
    assert_not agent.accessible_to?(@mike)
  end

  private
    def share_the_daily_summary_in_the_budget_project
      @guest = users(:customer_acme)
      @agent = agents(:daily_summary)
      @agent.update!(project: projects(:budget))
    end
end
