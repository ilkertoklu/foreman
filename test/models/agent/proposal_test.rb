require "test_helper"

class Agent::ProposalTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @amy = users(:amy_acme)
    @chat = @amy.chats.start("Every Monday at 9, sum up the invoices", model: ChatModel.default_for(@amy))
    stub_replies tool_call(:propose_agent, name: "Invoice summary", instructions: "Sum up the overdue ones.", trigger: "manual"), "OK."
    respond(@chat)
    @tool_call = @chat.undecided_tool_calls.sole
  end

  test "a proposal waits only for its chat's creator" do
    assert_equal @tool_call, Agent::Proposal.pending_for(@amy, @tool_call.id).tool_call
    assert_nil Agent::Proposal.pending_for(users(:mike_acme), @tool_call.id)

    @chat.decide @tool_call, approved: true
    assert_nil Agent::Proposal.pending_for(@amy, @tool_call.id)
  end

  test "adopting the edited form saves it as the proposal's agent, once, and the chat says so" do
    proposal = Agent::Proposal.pending_for(@amy, @tool_call.id)
    stub_replies "Set up."

    assert_difference -> { Agent.count } do
      assert proposal.adopt(@amy.agents.new(name: "Monday invoice summary", instructions: "Sum up the overdue ones.", trigger: "manual"))
    end
    assert_equal @tool_call, Agent.order(:id).last.proposal
    assert @chat.reload.responding?

    assert_no_difference -> { Agent.count } do
      perform_enqueued_jobs
    end
    assert_match "Agent set up (the person edited it in the form first): Monday invoice summary", @tool_call.reload.result.content
  end

  test "a proposal answered while the form is being saved saves no agent" do
    proposal = Agent::Proposal.pending_for(@amy, @tool_call.id)

    @chat.decide proposal.tool_call, approved: true

    assert_no_difference -> { Agent.count } do
      assert_not proposal.adopt(@amy.agents.new(name: "Invoice summary", instructions: "Sum up the overdue ones.", trigger: "manual"))
    end
  end
end
