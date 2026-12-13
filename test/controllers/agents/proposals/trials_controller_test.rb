require "test_helper"

class Agents::Proposals::TrialsControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
  end

  test "a proposal tried before it can run keeps its form, which still answers the proposal" do
    chat = users(:amy_acme).chats.start("Set up an agent", model: ChatModel.default_for(users(:amy_acme)))
    stub_replies tool_call(:propose_agent, name: "Invoice summary", instructions: "Sum up the overdue ones.", trigger: "manual"), "OK."
    respond(chat)
    tool_call = chat.undecided_tool_calls.sole

    post agents_proposal_trial_path(tool_call), params: { agent: { name: "Invoice summary", instructions: "", trigger_choice: "manual" } }
    assert_response :unprocessable_content
    assert_select "form#agent_form[action=?]", agents_proposal_adoption_path(tool_call)
    assert_select "#agent_try[formaction=?]", agents_proposal_trial_path(tool_call)
    assert_select "nav.crumbs a[href=?]", chat_path(chat)
  end

  test "a proposal already decided isn't tried" do
    chat = users(:amy_acme).chats.start("Set up an agent", model: ChatModel.default_for(users(:amy_acme)))
    stub_replies tool_call(:propose_agent, name: "Invoice summary", instructions: "Sum up the overdue ones.", trigger: "manual"), "OK."
    respond(chat)
    tool_call = chat.undecided_tool_calls.sole
    chat.decide tool_call, approved: false

    assert_no_difference -> { Chat.count } do
      post agents_proposal_trial_path(tool_call), params: { agent: { name: "Invoice summary", instructions: "Summarize", trigger_choice: "manual" } }
    end
    assert_redirected_to agents_recipes_path
  end
end
