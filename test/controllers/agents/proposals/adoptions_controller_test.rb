require "test_helper"

class Agents::Proposals::AdoptionsControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
  end

  test "editing a chat's agent proposal opens the form filled, and saving it answers the proposal" do
    chat = users(:amy_acme).chats.start("Every Monday at 9, sum up the invoices", model: ChatModel.default_for(users(:amy_acme)))
    stub_replies tool_call(:propose_agent, name: "Invoice summary", instructions: "Sum up the overdue ones.", trigger: "schedule", frequency: "weekly", day_of_week: 1, time_of_day: "09:00"),
      "OK."
    respond(chat)
    tool_call = chat.undecided_tool_calls.sole

    get new_agents_proposal_adoption_path(tool_call.id)
    assert_select "#agent_draft", count: 0
    assert_select "input[name='agent[name]'][value=?]", "Invoice summary"
    assert_select "form#agent_form[action=?]", agents_proposal_adoption_path(tool_call)
    assert_select "#agent_try[formaction=?]", agents_proposal_trial_path(tool_call)

    assert_difference -> { Agent.count } do
      assert_enqueued_with job: Chat::ResponseJob do
        post agents_proposal_adoption_path(tool_call), params: { agent: { name: "Monday invoice summary", instructions: "Sum up the overdue ones.",
          trigger: "schedule", frequency: "weekly", day_of_week: 1, time_of_day: "10:00" } }
      end
    end
    assert_redirected_to chat_path(chat)
    assert_equal "Monday invoice summary is set up.", flash[:notice]

    get new_agents_proposal_adoption_path(tool_call.id)
    assert_redirected_to agents_recipes_path
  end

  test "a proposal approved on its card in another tab isn't saved a second time from the form" do
    chat = users(:amy_acme).chats.start("Every Monday at 9, sum up the invoices", model: ChatModel.default_for(users(:amy_acme)))
    stub_replies tool_call(:propose_agent, name: "Invoice summary", instructions: "Sum up the overdue ones.", trigger: "manual"), "OK."
    respond(chat)
    tool_call = chat.undecided_tool_calls.sole
    get new_agents_proposal_adoption_path(tool_call.id)

    chat.decide tool_call, approved: true

    assert_no_difference -> { Agent.count } do
      post agents_proposal_adoption_path(tool_call), params: { agent: { name: "Invoice summary", instructions: "Sum up the overdue ones.", trigger: "manual" } }
    end
    assert_redirected_to agents_recipes_path
    assert_equal "Someone has already decided on this proposal.", flash[:notice]
  end

  test "someone else's proposal doesn't fill the form" do
    chat = users(:mike_acme).chats.start("Set up an agent", model: ChatModel.default_for(users(:mike_acme)))
    stub_replies tool_call(:propose_agent, name: "Hidden", instructions: "X", trigger: "manual"), "OK."
    respond(chat)

    get new_agents_proposal_adoption_path(chat.undecided_tool_calls.sole.id)
    assert_redirected_to agents_recipes_path
  end
end
