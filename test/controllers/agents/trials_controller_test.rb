require "test_helper"

class Agents::TrialsControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
  end

  test "trying the form runs it once as a rehearsal in a new chat, with only the tools it was given, and makes no agent" do
    connection = connect_fake_tools(users(:amy_acme))

    assert_no_difference -> { Agent.count } do
      post agents_trials_path, params: { agent: { name: "", instructions: "Summarize the open tickets.", trigger_choice: "manual", model: "fake:fake-model", connection_ids: [ "", connection.id ] } }
    end

    trial = Chat.last
    assert_redirected_to chat_path(trial)
    assert trial.rehearsal?
    assert trial.conversation?
    assert_equal "New agent · Rehearsal", trial.title
    assert_equal "Summarize the open tickets.", trial.acting_agent.instructions
    assert_equal [ connection ], trial.connections
  end

  test "a try needs to know what the agent should do, and keeps the form as it was" do
    assert_no_difference -> { Chat.count } do
      post agents_trials_path, params: { agent: { name: "Summary", instructions: "", trigger_choice: "manual", notify: "never" } }
    end

    assert_response :unprocessable_content
    assert_select "#agent_form input[name='agent[name]'][value=Summary]"
    assert_select "#agent_form input[name='agent[notify]'][value=never][checked]"
    assert_select ".field__error", "Instructions can’t be blank"
    assert_select "form#agent_form[action=?]", agents_path
  end

  test "a try keeps to the projects its maker sees" do
    hidden = Project.create!(account: accounts(:globex), creator: users(:zoe_globex), name: "Hidden")

    assert_no_difference -> { Chat.count } do
      post agents_trials_path, params: { agent: { instructions: "Summarize", trigger_choice: "manual", project_id: hidden.id } }
    end
    assert_response :unprocessable_content
  end

  test "a try runs the agent once by hand, so an unfinished watch or a mistyped recipient doesn't stop it" do
    assert_difference -> { Chat.count } do
      post agents_trials_path, params: { agent: { instructions: "Review new merge requests.", trigger_choice: "gitlab_mr", recipients: "team", model: "fake:fake-model" } }
    end

    assert_redirected_to chat_path(Chat.last)
    assert Chat.last.rehearsal?
  end
end
