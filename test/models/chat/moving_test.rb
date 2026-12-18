require "test_helper"

class Chat::MovingTest < ActiveSupport::TestCase
  setup do
    @amy = users(:amy_acme)
  end

  test "a conversation moves between projects and is hidden from guests on the way" do
    chat = @amy.chats.start("Budget", model: ChatModel.default_for(@amy), project: projects(:budget)).tap(&:show_to_guests)
    elsewhere = @amy.projects.create!(name: "Other")

    assert chat.move_to(elsewhere)
    assert_equal elsewhere, chat.reload.project
    assert_not chat.shown_to_guests?
  end

  test "staying in the same project changes nothing" do
    chat = @amy.chats.start("Budget", model: ChatModel.default_for(@amy), project: projects(:budget)).tap(&:show_to_guests)

    assert chat.move_to(projects(:budget))
    assert chat.reload.shown_to_guests?
  end

  test "an agent's run can't be moved into a project, only taken out of one it was put in" do
    run = agents(:daily_summary).start_run(trigger: :manual)

    assert_not run.movable_by?(@amy)
    assert_not run.move_to(projects(:budget))
    assert_nil run.reload.project

    run.update_column :project_id, projects(:budget).id
    assert run.move_to(nil)
    assert_nil run.reload.project
  end

  test "projects count the chats moved in and out" do
    project = projects(:budget)
    chat = @amy.chats.start("Hello", model: ChatModel.default_for(@amy))

    assert_difference -> { project.reload.chats_count }, 1 do
      chat.move_to(project)
    end
    assert_difference -> { project.reload.chats_count }, -1 do
      chat.move_to(nil)
    end
  end

  test "a chat can only join a project in its own account" do
    elsewhere = users(:zoe_globex).account.projects.create!(name: "Secret", creator: users(:zoe_globex))
    chat = @amy.chats.start("Hello", model: ChatModel.default_for(@amy))

    assert_not chat.move_to(elsewhere)
    assert_nil chat.reload.project
  end

  test "a member's chat can only join a project they can see" do
    member = users(:mike_acme)
    hidden = @amy.account.projects.create!(name: "Secret", creator: @amy, all_access: false)
    chat = member.chats.start("Hello", model: ChatModel.default_for(member))

    assert_not chat.move_to(hidden)
    assert_nil chat.reload.project

    hidden.accesses.create!(user: member)
    assert chat.move_to(hidden)
  end

  test "teammates' open streams reconnect, and are refused, once a chat leaves its project" do
    chat = @amy.chats.start("Budget", model: ChatModel.default_for(@amy))
    chat.move_to(projects(:budget))

    assert_broadcasts "action_cable/#{identities(:mike).to_gid_param}", 1 do
      assert_no_broadcasts "action_cable/#{identities(:amy).to_gid_param}" do
        chat.move_to(nil)
      end
    end
  end
end
