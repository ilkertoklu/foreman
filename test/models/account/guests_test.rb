require "test_helper"

class Account::GuestsTest < ActiveSupport::TestCase
  include ActionMailer::TestHelper

  setup do
    @account, @project = accounts(:acme), projects(:budget)
    @identity = Identity.create!(email_address: "dana.scott@client.example")
  end

  test "an invited guest is let into the project and named from their address" do
    guest = @account.invite_guest(@identity, to: @project)

    assert guest.guest?
    assert_equal "Dana Scott", guest.name
    assert_includes @project.guests, guest
    assert_equal [ @project ], Project.visible_to(guest)
  end

  test "the account's guests can be chosen for a project and let out of it" do
    guest = @account.invite_guest(@identity, to: @project)
    @project.seat([])
    assert_includes @project.people_to_choose_from, guest
    assert_not @project.reload.seated?(guest)

    @project.seat([ guest ])
    assert @project.reload.seated?(guest)
  end

  test "a guest takes no seat" do
    assert_no_difference -> { @account.seats } do
      @account.invite_guest(@identity, to: @project)
    end
  end

  test "inviting a member as a guest leaves them a member" do
    assert_nil @account.invite_guest(identities(:mike), to: @project)
    assert users(:mike_acme).reload.member?
  end

  test "inviting several guests mails the ones let in and leaves the members out" do
    invited, members = nil
    assert_enqueued_emails 1 do
      invited, members = @account.invite_guests([ @identity, identities(:mike) ], to: @project, by: users(:amy_acme))
    end

    assert_equal [ @identity ], invited
    assert_equal [ identities(:mike) ], members
  end

  test "a guest sees only the conversations in their projects that are shown to guests" do
    guest = @account.invite_guest(@identity, to: @project)
    amy = users(:amy_acme)
    shown = amy.chats.start("Budget", model: ChatModel.default_for(amy), project: @project).tap(&:show_to_guests)
    amy.chats.start("Internal matter", model: ChatModel.default_for(amy), project: @project)
    elsewhere = amy.chats.start("Elsewhere", model: ChatModel.default_for(amy), project: @account.projects.create!(name: "Other", creator: amy))
    elsewhere.show_to_guests

    assert_equal [ shown ], Chat.accessible_to(guest).to_a
  end

  test "only a project's conversation can be shown to guests, and moving it hides it again" do
    amy = users(:amy_acme)
    chat = amy.chats.start("Budget", model: ChatModel.default_for(amy))
    assert_not chat.show_to_guests

    chat.move_to(@project)
    chat.show_to_guests
    chat.move_to(@account.projects.create!(name: "Other", creator: amy))
    assert_not chat.reload.shown_to_guests?
  end

  test "a chat taken out of a deleted project is hidden from guests and can still be saved" do
    amy = users(:amy_acme)
    project = @account.projects.create!(name: "Temporary", creator: amy)
    chat = amy.chats.start("Budget", model: ChatModel.default_for(amy), project: project).tap(&:show_to_guests)

    project.destroy!

    assert_not chat.reload.shown_to_guests?
    assert chat.update(title: "Budget notes")
  end

  test "a join link never makes or promotes a guest" do
    guest = @account.invite_guest(@identity, to: @project)

    assert_raises(ActiveRecord::RecordNotFound) { @account.join(@identity, name: "Dana") }

    guest.deactivate
    assert_raises(ActiveRecord::RecordNotFound) { @account.join(@identity, name: "Dana") }
    assert guest.reload.guest?
  end

  test "a removed guest loses the projects they were let into" do
    guest = @account.invite_guest(@identity, to: @project)
    guest.deactivate

    assert_not_includes @project.reload.guests, guest
    assert_empty guest.guest_projects
  end

  test "an owner can make a guest a member, who then sees projects as members do" do
    guest = @account.invite_guest(@identity, to: @project)

    assert_difference -> { @account.seats }, +1 do
      guest.become_member
    end
    assert guest.member?
    assert_empty guest.guest_projects
  end

  test "a guest never looks after an agent" do
    guest = @account.invite_guest(@identity, to: @project)
    agent = agents(:daily_summary)

    assert_not agent.keepable_by?(guest)
    assert_not_includes agent.possible_keepers, guest
    assert_not Agent::Keeper.new(agent: agent, user: guest).valid?
    assert_not agent.keep_by([ guest ])
  end

  test "someone who looked after an agent and comes back as a guest stops, and its creator decides again" do
    agent = agents(:daily_summary)
    mike = users(:mike_acme)
    agent.keep_by([ mike ])
    mike.update_column :deactivated_at, Time.current

    @account.invite_guest(identities(:mike), to: @project)

    assert mike.reload.guest?
    assert_equal [ agent.creator ], agent.reload.keepers
  end
end
