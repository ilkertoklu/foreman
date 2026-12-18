require "test_helper"

class Agents::DraftsControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
  end

  test "a description fills the form in place" do
    stub_replies({ name: "Morning summary", instructions: "Summarize the open tickets.", trigger: "schedule", frequency: "daily", time_of_day: "08:30",
      day_of_week: 1, watch_preset: "", project_id: nil, connection_ids: [], delivery: "email" }.to_json)

    assert_no_difference -> { Agent.count } do
      post agents_draft_path, params: { draft: { description: "Sum up the tickets every morning" } }, as: :turbo_stream
    end

    assert_response :success
    assert_select "turbo-stream[action=replace][target=agent_form] form#agent_form[action=?]", agents_path
    assert_select "turbo-stream[action=replace][target=agent_form] #agent_try[formaction=?]", agents_trials_path
    assert_select "turbo-stream[action=replace][target=agent_form] input[name='agent[name]'][value=?]", "Morning summary"
    assert_select "turbo-stream[action=replace][target=agent_form] input[name='agent[trigger_choice]'][value=schedule][checked]"
    assert_select "turbo-stream[target=agent_draft_talk] .agent-builder__said", "Sum up the tickets every morning"
    assert_select "turbo-stream[target=agent_draft_talk] .agent-builder__answer", /I filled in the form/
  end

  test "a failed draft leaves the form alone and says why" do
    post agents_draft_path, params: { draft: { description: " " } }, as: :turbo_stream

    assert_select "turbo-stream[target=agent_draft_talk] [role=alert]", /in a few sentences/
    assert_select "turbo-stream[target=agent_form]", count: 0
  end

  test "too many drafts in a short time are turned back in the builder, keeping the description" do
    10.times { post agents_draft_path, params: { draft: { description: " " } }, as: :turbo_stream }

    post agents_draft_path, params: { draft: { description: "Sum up the tickets every morning" } }, as: :turbo_stream

    assert_response :success
    assert_select "turbo-stream[target=agent_draft_talk] .agent-builder__said", "Sum up the tickets every morning"
    assert_select "turbo-stream[target=agent_draft_talk] [role=alert]", "That’s a lot of drafts in a short time. Try again in a few minutes, or fill in the form yourself."
    assert_select "turbo-stream[target=agent_form]", count: 0
  end
end
