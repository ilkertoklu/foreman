require "test_helper"

class Agent::ApproverTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper, ActionMailer::TestHelper

  setup do
    @amy, @mike = users(:amy_acme), users(:mike_acme)
    @agent = agents(:daily_summary)
  end

  test "a new agent is looked after by its creator" do
    agent = @mike.agents.create!(name: "Summary", instructions: "Summarize", model: "fake:fake-model")

    assert_equal [ @mike ], agent.approvers
  end

  test "two approvers both see a run's decision, and once one decides it's gone for both" do
    creator, approver = users(:dana_globex, :zoe_globex)
    agents(:support_tickets).update_approvers [ creator, approver ]
    run, tool_call = chats(:support_tickets_run), ruby_llm_tool_calls(:support_tickets_run)

    assert_includes creator.pending_decisions, tool_call
    assert_equal [ tool_call ], approver.pending_decisions.to_a

    assert_enqueued_with(job: Turbo::Streams::BroadcastStreamJob, args: ->(args) { args.first == "#{creator.to_gid_param}:decision_queue" }) do
      assert_enqueued_with(job: Turbo::Streams::BroadcastStreamJob, args: ->(args) { args.first == "#{approver.to_gid_param}:decision_queue" }) do
        assert run.decide(tool_call, approved: false, by: approver)
      end
    end
    assert_not run.decide(tool_call, approved: true, by: creator)
    assert_not_includes creator.pending_decisions, tool_call
    assert_empty approver.pending_decisions
  end

  test "an approver taken off sees the agent's waiting decision leave their queue" do
    creator, approver = users(:dana_globex, :zoe_globex)
    agents(:support_tickets).update_approvers [ creator, approver ]

    assert_enqueued_with(job: Turbo::Streams::BroadcastStreamJob, args: ->(args) { args.first == "#{approver.to_gid_param}:decision_queue" }) do
      agents(:support_tickets).update_approvers [ creator ]
    end
    assert_empty approver.pending_decisions
  end

  test "the agent's own connection asks its approvers, not its creator once they've stepped back" do
    creator, approver = users(:dana_globex, :zoe_globex)

    agents(:support_tickets).update_approvers [ approver ]

    assert_not_includes creator.pending_decisions, ruby_llm_tool_calls(:support_tickets_run)
    assert_equal [ ruby_llm_tool_calls(:support_tickets_run) ], approver.pending_decisions.to_a
  end

  test "an approver approves and denies, but loosens nothing the creator set" do
    approver = users(:zoe_globex)
    agents(:weekly_report).update_approvers [ users(:dana_globex), approver ]
    run, tool_call = chats(:weekly_report_run), ruby_llm_tool_calls(:weekly_report_run)
    assert run.allowable_in_chat?(Decision.new(tool_call, chat: run), by: users(:dana_globex))

    assert_not run.allowable_in_chat?(Decision.new(tool_call, chat: run), by: approver)

    run.decide tool_call, approved: true, in_chat: true, by: approver

    assert_equal "approved", tool_call.reload.approval
  end

  test "approvers are active members of the account who can see the agent's project" do
    outsider = users(:zoe_globex)
    stranger = users(:bob_acme)
    @agent.update!(project: projects(:budget))
    projects(:budget).update!(all_access: false)

    assert_not @agent.update_approvers([ outsider ])
    assert_not @agent.update_approvers([ stranger ])
    assert_not @agent.update_approvers([])
    assert_equal [ @amy ], @agent.approvers.reload
    assert_equal [ @amy, @mike ], @agent.possible_approvers
    assert_not Agent::Approver.new(agent: @agent, user: stranger).valid?
  end

  test "who may keep, follow and decide for an agent is one query however many people the account has" do
    @agent.update!(project: projects(:budget))
    @agent.update_approvers [ @amy, @mike ]

    approvers, followers, pending = @agent.possible_approvers, @agent.run_followers, @mike.pending_decisions

    assert_queries_count(1) { approvers.to_a }
    assert_queries_count(1) { followers.to_a }
    assert_queries_count(1) { pending.to_a }
    assert_queries_count(2) { @agent.deciders.to_a }
    assert_queries_count(1) { @amy.pending_decision_counts_by_project }
    assert_queries_count(1) { @amy.waiting_chat_ids }
  end

  test "approvers who can no longer see the project leave the decisions to the creator" do
    stranger = users(:bob_acme)
    @agent.update_approvers [ stranger ]
    @agent.update!(project: projects(:budget))
    projects(:budget).update!(all_access: false)

    assert_equal [ @amy ], @agent.reload.deciders
  end

  test "an approver who loses the project stops reading the runs as well as deciding on them" do
    stranger = users(:bob_acme)
    @agent.update!(project: projects(:budget))
    projects(:budget).update!(all_access: false)
    projects(:budget).accesses.create!(user: stranger)
    @agent.update_approvers [ @amy, stranger ]
    run = @agent.run_later

    assert Chat.accessible_to(stranger).exists?(run.id)
    assert @agent.runs_visible_to?(stranger)

    projects(:budget).seat([])

    assert_not Chat.accessible_to(stranger.reload).exists?(run.id)
    assert_not @agent.runs_visible_to?(stranger)
    assert_not Agent.with_approver(stranger).exists?(@agent.id)
    assert_not_includes @agent.deciders, stranger
  end

  test "an approver who leaves stops approving for it, and the creator takes over when nobody's left" do
    @agent.update_approvers [ @mike ]

    @mike.deactivate(by: @amy)

    assert_equal [ @amy ], @agent.approvers.reload
  end

  test "an approver leaving while another leaves too hands the agent back to its creator once" do
    @agent.update_approvers [ @mike ]
    handed_back_as_the_other_left = -> { Agent.find(@agent.id).approverships.create!(user: @amy) }

    racing(handed_back_as_the_other_left) { Agent.find(@agent.id).remove_approver(@mike) }

    assert_equal [ @amy ], @agent.approvers.reload
  end

  test "handing an agent over puts the successor in the former creator's place" do
    @agent.update_approvers [ @amy, @mike ]
    successor = users(:bob_acme)

    @agent.hand_to successor

    assert_equal [ "Bob Carter", "Mike Davis" ], @agent.approvers.reload.map(&:name)
  end

  test "approvers read the agent's runs; the rest of the team doesn't" do
    run = @agent.run_later
    stranger = users(:bob_acme)

    assert_not Chat.accessible_to(@mike).exists?(run.id)
    assert_not @agent.runs_visible_to?(@mike)

    @agent.update_approvers [ @amy, @mike ]

    assert Chat.accessible_to(@mike).exists?(run.id)
    assert @agent.runs_visible_to?(@mike)
    assert_not Chat.accessible_to(stranger).exists?(run.id)
  end

  test "an approver taken off an agent outside any project has their open streams reconnect; one in a project still reads its runs and keeps them" do
    @agent.update_approvers [ @amy, @mike ]

    assert_broadcasts "action_cable/#{identities(:mike).to_gid_param}", 1 do
      assert_no_broadcasts "action_cable/#{identities(:amy).to_gid_param}" do
        @agent.update_approvers [ @amy ]
      end
    end
    assert_not @agent.runs_visible_to?(@mike)

    @agent.update!(project: projects(:budget))
    @agent.update_approvers [ @amy, @mike ]
    assert_no_broadcasts "action_cable/#{identities(:mike).to_gid_param}" do
      @agent.update_approvers [ @amy ]
    end
    assert @agent.runs_visible_to?(@mike)
  end

  test "a run's approval email goes to whoever decides it" do
    agent = agents(:support_tickets)
    agent.update_approvers users(:dana_globex, :zoe_globex)
    stub_replies tool_call(:fake_tools_create_ticket, title: "New", body: "Note"), "OK."

    assert_enqueued_emails 2 do
      respond agent.run_later
    end
  end
end
