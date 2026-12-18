require "test_helper"

class Agents::TokensControllerTest < ActionDispatch::IntegrationTest
  setup { within_account accounts(:acme) }

  test "a teammate who sees a shared agent can't renew its addresses" do
    agent = agents(:github_triage)
    agent.update!(project: projects(:budget))
    sign_in_as identities(:mike)

    assert_no_changes -> { agent.reload.token } do
      patch agent_token_path(agent)
    end

    assert_response :not_found
  end
end
