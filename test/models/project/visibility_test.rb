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

    @project.accesses.create!(user: @mike)
    assert_includes Project.visible_to(@mike), @project
    assert_equal [ @mike ], @project.members
  end

  test "owners see every project, members the open ones, their own and the ones they're invited to, guests the ones they're let into" do
    guest = users(:customer_acme)
    @project.update!(all_access: false)
    @project.accesses.create!(user: @mike)
    assert_seen_by_exactly @project, [ @amy, @mike, guest ]

    assert_seen_by_exactly @mike.projects.create!(name: "Open to everyone"), [ @amy, @mike, users(:bob_acme) ]
    assert_seen_by_exactly @mike.projects.create!(name: "Mike’s", all_access: false), [ @amy, @mike ]
  end

  test "nothing shows a project to someone from another account" do
    dana = users(:dana_globex)
    @project.update!(all_access: false, creator: dana)
    @project.accesses.create!(user: dana)
    @project.guests << accounts(:globex).users.create!(identity: identities(:customer), name: "Morgan", role: :guest)

    assert_seen_by_exactly @project, [ @amy, users(:customer_acme) ]
  end

  test "the creator sees their project without an invitation" do
    @project.update!(creator: @mike, all_access: false)

    assert_includes Project.visible_to(@mike), @project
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

  test "a guest let in by two people at once is let in once" do
    guest = users(:customer_acme)
    project = @amy.projects.create!(name: "Launch")
    project.guests.load

    Project.find(project.id).let_in(guest)
    project.let_in(guest)

    assert_equal [ guest ], project.reload.guests
  end

  test "only people from the project's own account can be chosen" do
    @project.seat([ users(:zoe_globex), @amy ])

    assert_empty @project.reload.members
    assert @project.seated?(@amy)
  end

  test "chats in an invite-only project are read by the people invited only" do
    chat = @amy.chats.start("Budget", model: ChatModel.default_for(@amy))
    chat.move_to(@project)
    assert_includes Chat.accessible_to(@mike), chat

    assert_broadcasts "action_cable/#{identities(:mike).to_gid_param}", 1 do
      @project.update!(all_access: false)
    end
    assert_not_includes Chat.accessible_to(@mike), chat

    @project.accesses.create!(user: @mike)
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

  private
    def assert_seen_by_exactly(project, people)
      assert_equal people.sort_by(&:id), project.viewers.sort_by(&:id), project.name
      User.find_each do |user|
        assert_equal people.include?(user), Project.visible_to(user).include?(project), "#{project.name} / #{user.name}"
      end
    end
end
