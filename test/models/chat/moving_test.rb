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
end
