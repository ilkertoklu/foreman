require "test_helper"

class User::DeactivatableTest < ActiveSupport::TestCase
  include ActionCable::TestHelper

  setup do
    @amy, @mike = users(:amy_acme), users(:mike_acme)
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

  test "removing a member stops their answers in progress" do
    mike = users(:mike_acme)
    chat = mike.chats.start("Hello", model: ChatModel.default_for(mike))

    mike.deactivate

    assert chat.reload.cancelled?
  end
end
