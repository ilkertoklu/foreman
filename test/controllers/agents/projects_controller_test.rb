require "test_helper"

class Agents::ProjectsControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
    @agent = agents(:invoices)
    @agent.update!(project: projects(:budget))
  end

  test "the jump panel's menu fetches the move form into its dialog with the agent's project chosen" do
    get chats_path
    assert_select "#jump_panel a[href=?][data-turbo-frame=dialog_form]", edit_agent_project_path(@agent), text: /Change project/

    get edit_agent_project_path(@agent), headers: { "Turbo-Frame" => "dialog_form" }
    assert_select "turbo-frame#dialog_form form[action=?][data-turbo-frame=_top]", agent_project_path(@agent) do
      assert_select "select[name='agent[project_id]'] option[selected][value=?]", projects(:budget).id.to_s
    end
  end

  test "moving an agent goes back to the page it was moved from and says where it went" do
    patch agent_project_path(@agent), params: { agent: { project_id: "" } }, headers: { "Referer" => chats_url }

    assert_redirected_to chats_url
    assert_nil @agent.reload.project
    assert_equal "#{@agent.name} is no longer in a project.", flash[:notice]

    patch agent_project_path(@agent), params: { agent: { project_id: projects(:budget).id } }

    assert_redirected_to agent_path(@agent)
    assert_equal projects(:budget), @agent.reload.project
    assert_equal "#{@agent.name} moved to #{projects(:budget).name}. Everyone in the project can talk to it.", flash[:notice]
  end

  test "an agent that no longer passes its checks stays where it is and says why" do
    @agent.update_columns(trigger: "outlook")

    patch agent_project_path(@agent), params: { agent: { project_id: "" } }

    assert_redirected_to agent_path(@agent)
    assert_equal projects(:budget), @agent.reload.project
    assert_equal "Trigger needs Microsoft 365 connected first on the Connections page", flash[:alert]
  end

  test "an agent can't move into a project its owner can't see, nor be moved by someone else" do
    elsewhere = accounts(:globex).projects.create!(name: "Hidden", creator: users(:zoe_globex))

    patch agent_project_path(@agent), params: { agent: { project_id: elsewhere.id } }
    assert_response :not_found
    assert_equal projects(:budget), @agent.reload.project

    sign_in_as identities(:mike)
    get edit_agent_project_path(@agent)
    assert_response :not_found
    patch agent_project_path(@agent), params: { agent: { project_id: "" } }
    assert_response :not_found
  end
end
