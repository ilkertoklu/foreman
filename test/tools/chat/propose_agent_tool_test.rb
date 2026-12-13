require "test_helper"

class Chat::ProposeAgentToolTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @user = users(:amy_acme)
    @connection = connect_fake_tools(@user)
    @chat = @user.chats.start("Every Monday at 9, list the overdue invoices and draft reminders to the customers",
      model: ChatModel.default_for(@user))
  end

  test "the assistant is told to propose an agent for recurring work, and is given the tool" do
    respond(@chat)

    assert_match "propose_agent", sent_instructions(@chat)
    assert_match "#{@connection.id}: Fake Tools", llm(@chat).tools[:propose_agent].description
  end

  test "a proposal waits on its card, and approving it saves the agent with its trigger" do
    propose
    assert @chat.reload.waiting_for_approval?
    assert_no_difference -> { Agent.count } do
      assert_equal [ "propose_agent" ], @chat.undecided_tool_calls.map(&:name)
    end

    stub_replies "Set up."
    assert_difference -> { @user.agents.count } do
      @chat.decide @chat.undecided_tool_calls.sole, approved: true
      perform_enqueued_jobs
    end

    agent = @user.agents.order(:id).last
    assert_equal [ "Invoice reminder", "schedule", "weekly", 1, "09:00" ], [ agent.name, agent.trigger, agent.frequency, agent.day_of_week, agent.time_of_day ]
    assert_equal "Every Monday at 09:00", agent.trigger_summary
    assert_equal [ @connection.id ], agent.connection_ids
    assert agent.next_run_at.monday?

    result = @chat.messages.where(role: "tool").order(:id).last.content
    assert_match "Agent set up: Invoice reminder", result
    assert_match %r{/agents/#{agent.id}}, result
    assert_equal "Set up.", @chat.reload.messages.order(:id).last.content
  end

  test "the copy every reader of a project chat gets links to the saved agent only once they can all see it" do
    @chat.update!(project: projects(:budget))
    propose
    stub_replies "Set up."
    @chat.decide @chat.undecided_tool_calls.sole, approved: true

    shared = capture_turbo_stream_broadcasts([ @chat, :messages ]) { perform_enqueued_jobs }
    assert shared.any? { Nokogiri::HTML5.fragment(it.to_html).at_css(".agent-proposal.approval--signed") }
    shared.each { assert_nil Nokogiri::HTML5.fragment(it.to_html).at_css(".agent-proposal__adopted") }

    @user.agents.order(:id).last.update!(project: projects(:budget))
    @chat.post "Thanks"
    stub_replies "You’re welcome."
    shared = capture_turbo_stream_broadcasts([ @chat, :messages ]) { respond(@chat) }
    assert shared.any? { Nokogiri::HTML5.fragment(it.to_html).at_css(".agent-proposal__adopted a") }
  end

  test "denying it saves nothing" do
    propose
    stub_replies "OK, I didn’t set it up."

    assert_no_difference -> { Agent.count } do
      @chat.decide @chat.undecided_tool_calls.sole, approved: false
      perform_enqueued_jobs
    end
    assert @chat.reload.idle?
  end

  test "a project or connection the person can't use goes back to the model without a card" do
    others = connect_fake_tools(users(:zoe_globex))

    [ { connection_ids: [ others.id ] }, { project_id: 999_999 } ].each do |unreachable|
      assert_no_difference -> { Agent.count } do
        propose(**unreachable)
      end
      assert @chat.reload.idle?
      assert_match "Agent not proposed", @chat.messages.where(role: "tool").order(:id).last.content
    end
  end

  test "the proposal reaches the chat's creator drawn for them, to approve, and everyone else quiet, with nothing to press" do
    shared = capture_turbo_stream_broadcasts([ @chat, :messages ]) do
      @own = capture_turbo_stream_broadcasts([ @chat, :messages, @user ]) { propose }
    end

    messages = ->(streams) { Nokogiri::HTML5.fragment(streams.reverse.find { it["action"] == "replace" && it["target"] == "messages" }.to_html) }
    own = messages.(@own)
    assert_equal "Waiting for your approval · Agent proposal", own.at_css(".agent-proposal:not(.approval--others) .approval__status").text
    assert own.at_css(".agent-proposal form[action$='/approval']")
    assert own.at_css(".agent-proposal a[href$='/adoption/new']")

    everyone = messages.(shared)
    assert_equal "Waiting for Amy Young to approve · Agent proposal", everyone.at_css(".agent-proposal.approval--others .approval__status").text
    assert_empty everyone.css(".agent-proposal form, .agent-proposal a, .agent-proposal .approval__reason")
  end

  private
    def propose(**overrides)
      stub_replies tool_call(:propose_agent, **{
        name: "Invoice reminder", instructions: "List the overdue invoices and draft a reminder for each customer.",
        trigger: "schedule", frequency: "weekly", day_of_week: 1, time_of_day: "09:00", connection_ids: [ @connection.id ], delivery: "email"
      }.merge(overrides)), "OK."
      respond(@chat)
    end
end
