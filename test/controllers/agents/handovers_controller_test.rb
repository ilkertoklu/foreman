require "test_helper"

class Agents::HandoversControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    @mike, @amy = users(:mike_acme), users(:amy_acme)
  end

  test "an owner hands someone's agent to another member, says what they haven't connected, and it's on record" do
    connect_fake_tools(@mike)
    @mike.connections.create!(integration_key: "hubspot", access_token: "h", status: :connected)
    agent = @mike.agents.create!(name: "Summary", instructions: "Summarize", connection_ids: @mike.connections.ids)

    sign_in_as identities(:amy)
    get agent_path(agent)
    assert_select "#handover_dialog select[name='handover[user_id]'] option[value=?]", @amy.id.to_s
    assert_select "#agent-menu a[href=?]", edit_agent_path(agent), count: 0

    post agent_handover_path(agent), params: { handover: { user_id: @amy.id } }

    assert_redirected_to agent_path(agent)
    assert_equal "Summary now works on Amy Young’s behalf. Amy Young hasn’t connected Fake Tools and HubSpot, so the agent will work without them.", flash[:notice]
    assert_equal @amy, agent.reload.creator
  end

  test "an owner pauses and deletes someone else's agent but doesn't edit it" do
    agent = @mike.agents.create!(name: "Summary", instructions: "Summarize")
    sign_in_as identities(:amy)

    post agent_pause_path(agent)
    assert agent.reload.paused?

    get edit_agent_path(agent)
    assert_response :not_found

    delete agent_path(agent)
    assert_not Agent.exists?(agent.id)
  end

  test "a member can't hand over, even their own agent" do
    agent = @mike.agents.create!(name: "Summary", instructions: "Summarize")
    sign_in_as identities(:mike)

    post agent_handover_path(agent), params: { handover: { user_id: @amy.id } }
    assert_response :forbidden
    assert_equal @mike, agent.reload.creator
  end
end
