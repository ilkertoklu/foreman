require "test_helper"

class Agents::TeamsAnswersControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
    @agent = agents(:daily_summary)
    @agent.update!(project: projects(:budget))
    @place = accounts(:acme).create_teams_place!(tenant_id: "tenant-acme", name: "Acme Inc.")
  end

  test "an owner makes a shared agent answer in Teams from its page, and stops it" do
    get agent_path(@agent)
    assert_select "#agent-menu form[action=?] button", agent_teams_answer_path(@agent), "Answer in Teams"

    post agent_teams_answer_path(@agent)
    assert_redirected_to agent_path(@agent)
    assert_equal @agent, @place.reload.agent

    get agent_path(@agent)
    assert_select "#agent_card_when li", /Acme Inc. · when someone mentions Foreman/
    assert_select "#agent-menu form[action=?] button", agent_teams_answer_path(@agent), "Stop answering in Teams"

    delete agent_teams_answer_path(@agent)
    assert_nil @place.reload.agent
  end

  test "an agent only its maker uses can't answer in Teams" do
    agent = agents(:invoices)

    get agent_path(agent)
    assert_select "form[action=?]", agent_teams_answer_path(agent), count: 0

    post agent_teams_answer_path(agent)
    assert_nil @place.reload.agent
  end

  test "a member sees where the agent answers but can't change it" do
    @place.update!(agent: @agent)
    sign_in_as identities(:mike)

    get agent_path(@agent)
    assert_select "#agent_card_when li", /Acme Inc. · when someone mentions Foreman/
    assert_select "form[action=?]", agent_teams_answer_path(@agent), count: 0

    delete agent_teams_answer_path(@agent)
    assert_response :not_found
    assert_equal @agent, @place.reload.agent
  end
end
