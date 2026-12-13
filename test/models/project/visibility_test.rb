require "test_helper"

class Project::VisibilityTest < ActiveSupport::TestCase
  include ActionCable::TestHelper

  setup do
    @amy, @mike = users(:amy_acme), users(:mike_acme)
    @project = projects(:budget)
    @project.update!(creator: @amy)
  end

  test "a project is open to everyone until it's kept to the people invited" do
    assert_includes Project.visible_to(@mike), @project
    assert_not @project.invite_only?

    @project.update!(all_access: false)

    assert_not_includes Project.visible_to(@mike), @project
    assert_includes Project.visible_to(@amy), @project

    @project.invite(@mike)
    assert @project.visible_to?(@mike)
    assert_equal [ @mike ], @project.members
  end

  test "the people who see a project are exactly the ones it is visible to" do
    newcomer = users(:bob_acme)
    @project.update!(all_access: false)
    @project.invite(@mike)
    @mike.projects.create!(name: "Mike’in", all_access: false)
    @amy.projects.create!(name: "Open to no one", all_access: false)
    @amy.projects.create!(name: "Open to everyone")

    Project.find_each do |project|
      User.find_each do |user|
        assert_equal project.visible_to?(user), project.viewers.include?(user), "#{project.name} / #{user.name}"
      end
    end
    assert_not_includes @project.viewers, newcomer
  end

  test "the creator sees their project without an invitation" do
    @project.update!(creator: @mike, all_access: false)

    assert @project.visible_to?(@mike)
    assert_not_includes @project.people_to_choose_from, @mike
    assert_equal [ @mike, @amy ], @project.people_always_on
  end

  test "choosing the people on a project invites members, lets guests in and takes the rest off" do
    guest = users(:customer_acme)
    @project.update!(all_access: false)
    @project.seat([ @mike, guest ])

    assert_equal [ @mike ], @project.reload.members
    assert_equal [ guest ], @project.guests

    assert_broadcasts "action_cable/#{identities(:mike).to_gid_param}", 1 do
      @project.seat([])
    end
    assert_empty @project.reload.members
    assert_empty @project.guests
  end

  test "only people from the project's own account can be chosen" do
    @project.seat([ users(:zoe_globex), @amy ])

    assert_empty @project.reload.members
    assert @project.seated?(@amy)
  end

  test "guests and other accounts can't be invited" do
    @project.update!(all_access: false)

    @project.invite(users(:customer_acme))
    @project.invite(users(:zoe_globex))

    assert_empty @project.members
  end

  test "chats in an invite-only project are read by the people invited only" do
    chat = @amy.chats.start("Budget", model: ChatModel.default_for(@amy))
    chat.move_to(@project)
    assert_includes Chat.accessible_to(@mike), chat

    assert_broadcasts "action_cable/#{identities(:mike).to_gid_param}", 1 do
      @project.update!(all_access: false)
    end
    assert_not_includes Chat.accessible_to(@mike), chat

    @project.invite(@mike)
    assert_includes Chat.accessible_to(@mike), chat

    assert_broadcasts "action_cable/#{identities(:mike).to_gid_param}", 1 do
      @project.seat([])
    end
    assert_not_includes Chat.accessible_to(@mike), chat
  end

  test "saving an invite-only project again reconnects nobody" do
    @project.update!(all_access: false)

    assert_no_broadcasts "action_cable/#{identities(:mike).to_gid_param}" do
      @project.update!(all_access: false, name: "Budget 2026")
    end
  end
end
