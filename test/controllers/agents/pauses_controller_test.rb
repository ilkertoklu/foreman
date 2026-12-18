require "test_helper"

class Agents::PausesControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    @agent = agents(:github_triage)
    @agent.update!(project: projects(:budget))
    sign_in_as identities(:mike)
  end

  test "a teammate who sees a shared agent can't pause it" do
    post agent_pause_path(@agent)

    assert_response :not_found
    assert_not @agent.reload.paused?
  end

  test "a teammate who sees a shared agent can't resume it" do
    @agent.pause_by(users(:amy_acme))

    delete agent_pause_path(@agent)

    assert_response :not_found
    assert @agent.reload.paused?
  end
end
