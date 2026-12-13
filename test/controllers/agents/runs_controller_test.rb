require "test_helper"

class Agents::RunsControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
  end

  test "run now opens the run" do
    post agent_runs_path(agents(:github_triage))
    assert_redirected_to chat_path(agents(:github_triage).runs.first)
    assert_not agents(:github_triage).runs.first.rehearsal?
  end
end
