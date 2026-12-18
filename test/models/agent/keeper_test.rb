require "test_helper"

class Agent::KeeperTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper, ActionMailer::TestHelper

  setup do
    @amy, @mike = users(:amy_acme), users(:mike_acme)
    @agent = agents(:daily_summary)
  end

  test "a new agent is looked after by its creator" do
    agent = @mike.agents.create!(name: "Summary", instructions: "Summarize", model: "fake:fake-model")

    assert_equal [ @mike ], agent.keepers
  end

  test "two keepers both see a run's decision, and once one decides it's gone for both" do
    creator, keeper = users(:dana_globex, :zoe_globex)
    agents(:support_tickets).keep_by [ creator, keeper ]
    run, tool_call = chats(:support_tickets_run), ruby_llm_tool_calls(:support_tickets_run)

    assert_includes creator.pending_decisions, tool_call
    assert_equal [ tool_call ], keeper.pending_decisions.to_a

    assert_enqueued_with(job: Turbo::Streams::BroadcastStreamJob, args: ->(args) { args.first == "#{creator.to_gid_param}:decision_queue" }) do
      assert_enqueued_with(job: Turbo::Streams::BroadcastStreamJob, args: ->(args) { args.first == "#{keeper.to_gid_param}:decision_queue" }) do
        assert run.decide(tool_call, approved: false, by: keeper)
      end
    end
    assert_not run.decide(tool_call, approved: true, by: creator)
    assert_not_includes creator.pending_decisions, tool_call
    assert_empty keeper.pending_decisions
  end

  test "a keeper taken off sees the agent's waiting decision leave their queue" do
    creator, keeper = users(:dana_globex, :zoe_globex)
    agents(:support_tickets).keep_by [ creator, keeper ]

    assert_enqueued_with(job: Turbo::Streams::BroadcastStreamJob, args: ->(args) { args.first == "#{keeper.to_gid_param}:decision_queue" }) do
      agents(:support_tickets).keep_by [ creator ]
    end
    assert_empty keeper.pending_decisions
  end

  test "the agent's own connection asks its keepers, not its creator once they've stepped back" do
    creator, keeper = users(:dana_globex, :zoe_globex)

    agents(:support_tickets).keep_by [ keeper ]

    assert_not_includes creator.pending_decisions, ruby_llm_tool_calls(:support_tickets_run)
    assert_equal [ ruby_llm_tool_calls(:support_tickets_run) ], keeper.pending_decisions.to_a
  end

  test "a keeper approves and denies, but loosens nothing the creator set" do
    keeper = users(:zoe_globex)
    agents(:weekly_report).keep_by [ users(:dana_globex), keeper ]
    run, tool_call = chats(:weekly_report_run), ruby_llm_tool_calls(:weekly_report_run)
    assert run.allowable_in_chat?(tool_call, by: users(:dana_globex))

    assert_not run.allowable_in_chat?(tool_call, by: keeper)

    run.decide tool_call, approved: true, in_chat: true, by: keeper

    assert_equal "approved", tool_call.reload.approval
    assert_empty run.reload.allowed_tool_names
  end

  test "keepers are active members of the account who can see the agent's project" do
    outsider = users(:zoe_globex)
    stranger = users(:bob_acme)
    @agent.update!(project: projects(:budget))
    projects(:budget).update!(all_access: false)

    assert_not @agent.keep_by([ outsider ])
    assert_not @agent.keep_by([ stranger ])
    assert_not @agent.keep_by([])
    assert_equal [ @amy ], @agent.keepers.reload
    assert_equal [ @amy, @mike ], @agent.possible_keepers
    assert_not Agent::Keeper.new(agent: @agent, user: stranger).valid?
  end

  test "who may keep, follow and decide for an agent is one query however many people the account has" do
    @agent.update!(project: projects(:budget))
    @agent.keep_by [ @amy, @mike ]

    keepers, followers, pending = @agent.possible_keepers, @agent.run_followers, @mike.pending_decisions

    assert_queries_count(1) { keepers.to_a }
    assert_queries_count(1) { followers.to_a }
    assert_queries_count(1) { pending.to_a }
    assert_queries_count(2) { @agent.deciders.to_a }
    assert_queries_count(1) { @amy.pending_decision_counts_by_project }
    assert_queries_count(1) { @amy.waiting_chat_ids }
  end

  test "keepers who can no longer see the project leave the decisions to the creator" do
    stranger = users(:bob_acme)
    @agent.keep_by [ stranger ]
    @agent.update!(project: projects(:budget))
    projects(:budget).update!(all_access: false)

    assert_equal [ @amy ], @agent.reload.deciders
  end

  test "a keeper who loses the project stops reading the runs as well as deciding on them" do
    stranger = users(:bob_acme)
    @agent.update!(project: projects(:budget))
    projects(:budget).update!(all_access: false)
    projects(:budget).accesses.create!(user: stranger)
    @agent.keep_by [ @amy, stranger ]
    run = @agent.run_later

    assert Chat.accessible_to(stranger).exists?(run.id)
    assert @agent.runs_visible_to?(stranger)

    projects(:budget).seat([])

    assert_not Chat.accessible_to(stranger.reload).exists?(run.id)
    assert_not @agent.runs_visible_to?(stranger)
    assert_not Agent.kept_by(stranger).exists?(@agent.id)
    assert_not_includes @agent.deciders, stranger
  end

  test "a keeper who leaves stops looking after it, and the creator takes over when nobody's left" do
    @agent.keep_by [ @mike ]

    @mike.deactivate(by: @amy)

    assert_equal [ @amy ], @agent.keepers.reload
  end

  test "handing an agent over puts the successor in the former creator's place" do
    @agent.keep_by [ @amy, @mike ]
    successor = users(:bob_acme)

    @agent.hand_to successor

    assert_equal [ "Bob Carter", "Mike Davis" ], @agent.keepers.reload.map(&:name)
  end

  test "keepers read the agent's runs; the rest of the team doesn't" do
    run = @agent.run_later
    stranger = users(:bob_acme)

    assert_not Chat.accessible_to(@mike).exists?(run.id)
    assert_not @agent.runs_visible_to?(@mike)

    @agent.keep_by [ @amy, @mike ]

    assert Chat.accessible_to(@mike).exists?(run.id)
    assert @agent.runs_visible_to?(@mike)
    assert_not Chat.accessible_to(stranger).exists?(run.id)
  end

  test "a run's approval email goes to whoever decides it" do
    agent = agents(:support_tickets)
    agent.keep_by users(:dana_globex, :zoe_globex)
    stub_replies tool_call(:fake_tools_create_ticket, title: "New", body: "Note"), "OK."

    assert_enqueued_emails 2 do
      respond agent.run_later
    end
  end
end
