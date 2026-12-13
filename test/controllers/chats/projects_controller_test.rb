require "test_helper"

class Chats::ProjectsControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
    @chat = users(:amy_acme).chats.start("Summarize the budget lines", model: ChatModel.default_for(users(:amy_acme)), project: projects(:budget))
  end

  test "the jump panel's menu fetches the move form into its dialog with the chat's project chosen, and the move leaves the frame for the page" do
    get chats_path
    assert_select "#jump_panel a[href=?][data-turbo-frame=dialog_form]", edit_chat_project_path(@chat), text: /Change project/

    get edit_chat_project_path(@chat), headers: { "Turbo-Frame" => "dialog_form" }
    assert_select "turbo-frame#dialog_form form[action=?][data-turbo-frame=_top]", chat_project_path(@chat) do
      assert_select "#dialog_form_title", "Move to a project"
      assert_select "select[name='chat[project_id]'] option[selected][value=?]", projects(:budget).id.to_s
    end
  end

  test "only the chat's own person gets the move form" do
    sign_in_as identities(:mike)

    get edit_chat_project_path(@chat)
    assert_response :not_found
  end

  test "a conversation with an agent taken out of its project stays with the agent's readers" do
    start_an_answered_chat_outside_any_project
    agent = agents(:daily_summary).tap { it.update!(project: projects(:budget)) }
    chat = agent.start_conversation("How long is the refund window?", by: users(:amy_acme))
    chat.move_to(projects(:budget))
    sign_in_as identities(:amy)

    patch chat_project_path(chat), params: { chat: { project_id: "" } }
    assert_nil chat.reload.project
    assert_equal "Took the chat out of the project. Now only you and the people who can see #{agent.name} can read it.", flash[:notice]
  end

  test "a chat can't move into another account's project or a deleted one" do
    start_an_answered_chat_outside_any_project
    elsewhere = accounts(:globex).projects.create!(name: "Secret", creator: users(:zoe_globex))
    sign_in_as identities(:amy)

    patch chat_project_path(@chat), params: { chat: { project_id: elsewhere.id } }
    assert_response :not_found

    patch chat_project_path(@chat), params: { chat: { project_id: elsewhere.id + 1 } }
    assert_response :not_found
    assert_nil @chat.reload.project_id
  end

  test "a chat can't move into a project in the account its mover can't see" do
    hidden = accounts(:acme).projects.create!(name: "Management", creator: users(:amy_acme), all_access: false)
    chat = users(:mike_acme).chats.start("Summarize the budget lines", model: ChatModel.default_for(users(:mike_acme)))
    respond(chat)
    sign_in_as identities(:mike)

    patch chat_project_path(chat), params: { chat: { project_id: hidden.id } }
    assert_response :not_found
    assert_nil chat.reload.project_id
  end

  test "moving a chat without a project field is a bad request" do
    start_an_answered_chat_outside_any_project
    sign_in_as identities(:amy)

    patch chat_project_path(@chat)
    assert_response :bad_request
  end

  private
    def start_an_answered_chat_outside_any_project
      @chat = users(:amy_acme).chats.start("Summarize the budget lines", model: ChatModel.default_for(users(:amy_acme)))
      respond(@chat)
    end
end
