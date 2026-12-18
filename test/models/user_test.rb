require "test_helper"

class UserTest < ActiveSupport::TestCase
  include ActionCable::TestHelper

  setup do
    @amy, @mike = users(:amy_acme), users(:mike_acme)
    @account = accounts(:acme)
  end

  test "an owner manages members, guests and other owners, but not the account's only owner" do
    guest = users(:customer_acme)

    assert @mike.manageable_by?(@amy)
    assert guest.manageable_by?(@amy)
    assert_not @amy.manageable_by?(@amy), "the only owner can't step down or leave"
    assert_not guest.manageable_by?(@mike)
    assert_not users(:dana_globex).manageable_by?(@amy)

    @mike.update!(role: :owner)
    assert @amy.manageable_by?(@mike)
    assert @amy.manageable_by?(@amy)
  end

  test "a member removed by an owner loses the account and their tools, their agents pause in the owner's name, and the join link changes" do
    connect_fake_tools(@mike)
    agent = @mike.agents.create!(name: "Summary", instructions: "Summarize")

    assert_changes -> { accounts(:acme).reload.join_code } do
      @mike.deactivate(by: @amy)
    end

    assert @mike.reload.deactivated?
    assert_empty @mike.connections
    assert_equal @amy, agent.reload.pause.creator
    assert_not_includes identities(:mike).accounts, accounts(:acme)
  end

  test "a member who leaves keeps the join link as it was" do
    assert_no_changes -> { accounts(:acme).reload.join_code } do
      @mike.deactivate
    end
    assert @mike.reload.deactivated?
  end

  test "a removed member's shared chats and projects stay with the team" do
    shared = @mike.chats.start("Budget line items", model: ChatModel.default_for(@mike), project: projects(:budget))
    project = @mike.projects.create!(account: accounts(:acme), name: "Campaign")

    @mike.deactivate(by: @amy)

    assert_equal projects(:budget), shared.reload.project
    assert Project.exists?(project.id)
  end

  test "a removed member's open streams reconnect and check their access again" do
    assert_broadcasts "action_cable/#{identities(:mike).to_gid_param}", 1 do
      @mike.deactivate(by: @amy)
    end
  end

  test "an owner made a member has their open streams reconnect and check their access again, while the last owner stays and keeps theirs" do
    @mike.owner!

    assert_broadcasts "action_cable/#{identities(:mike).to_gid_param}", 1 do
      assert @mike.demote_unless_last_owner
    end
    assert @mike.member?

    assert_no_broadcasts "action_cable/#{identities(:amy).to_gid_param}" do
      assert_not @amy.demote_unless_last_owner
    end
  end

  test "reconnecting a group of people reads their identities in one go" do
    assert_broadcasts "action_cable/#{identities(:mike).to_gid_param}", 1 do
      assert_queries_count(2) { @account.users.reconnect_streams }
    end
  end

  test "what the person wrote about themselves reaches every chat" do
    user = users(:amy_acme)
    user.update!(instructions: "I'm the finance manager. Give figures in thousands.")

    system = sent_instructions(user.chats.start("Budget", model: ChatModel.default_for(user)).tap { respond(it) })
    assert_match "Amy Young said this about themselves and their preferences:\nI'm the finance manager. Give figures in thousands.", system
  end

  test "nobody has a budget until the account sets one" do
    assert_nil @mike.monthly_credit_budget
    assert_not @mike.over_budget?

    @account.update!(member_credit_budget: 50)
    assert_equal 50, @mike.reload.monthly_credit_budget
  end

  test "a person past their budget gets no more answers this month, but free models still work" do
    @account.update!(member_credit_budget: 60)
    stub_replies "Long", cost: 1
    first = @mike.chats.start("Hello", model: ChatModel.default_for(@mike)).tap { respond(it) }
    assert @mike.over_budget?
    assert_equal 100, @mike.credits_spent

    chat = @mike.chats.start("Once more", model: ChatModel.default_for(@mike))
    respond(chat)

    assert chat.reload.failed?
    assert_match "monthly credit limit", chat.reply_error
    assert_match "Billing", chat.reply_error
    assert_equal [ 1, 0 ], [ model_calls(first), model_calls(chat) ]

    assert_not users(:amy_acme).over_budget?
  end

  test "an agent's run spends from its creator's budget" do
    @account.update!(member_credit_budget: 1)
    stub_replies "Long", cost: 1
    respond(agents(:daily_summary).run_later)

    run = agents(:daily_summary).run_later
    respond(run)

    assert run.reload.failed?
    assert_match "monthly credit limit", run.reply_error
  end

  test "last month's spending doesn't count" do
    @account.update!(member_credit_budget: 10)
    @account.credit_charges.create!(user: @mike, amount: 50, created_at: 1.month.ago)

    assert_not @mike.over_budget?
  end

  test "without billing, a spent budget doesn't stop anyone" do
    @account.update!(member_credit_budget: 10)
    @account.credit_charges.create!(user: @mike, amount: 50)

    without_billing { assert_not @mike.over_budget? }
  end
end
