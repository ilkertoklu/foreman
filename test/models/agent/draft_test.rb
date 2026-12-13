require "test_helper"

class Agent::DraftTest < ActiveSupport::TestCase
  setup do
    @user = users(:amy_acme)
  end

  test "a description becomes a filled, unsaved agent" do
    project = projects(:budget)
    connection = connect_fake_tools(@user)
    stub_replies({ name: "Morning bug summary", instructions: "Sum up the open bugs by priority.", trigger: "schedule", frequency: "weekdays",
      time_of_day: "09:00", day_of_week: 1, watch_preset: "", project_id: project.id, connection_ids: [ connection.id ], delivery: "email" }.to_json)

    agent = nil
    asked = requested_messages { agent = Agent::Draft.new(@user, "Every morning at 9, sum up the open bugs").to_agent }.sole

    assert agent.new_record?
    assert_equal [ "Morning bug summary", "schedule", "weekdays", "09:00" ], [ agent.name, agent.trigger, agent.frequency, agent.time_of_day ]
    assert_equal [ connection.id ], agent.connection_ids
    assert_equal project.id, agent.project_id
    assert agent.valid?

    prompt = asked.map(&:content).join("\n")
    assert_match "Every morning at 9, sum up the open bugs", prompt
    assert_match "Turn the work the person described into agent settings", asked.first.content
    assert_match "#{connection.id}: Fake Tools", prompt
  end

  test "a monthly job at two times, and one every few minutes" do
    stub_replies({ name: "Month start", instructions: "Summarize", trigger: "schedule", frequency: "monthly", time_of_day: "09:00, 17:30", day_of_week: 1,
      day_of_month: 3, interval_minutes: 30, watch_preset: "", project_id: nil, connection_ids: [], delivery: "email" }.to_json)
    agent = Agent::Draft.new(@user, "On the 3rd of every month, sum up the invoices in the morning and evening").to_agent
    assert_equal "On day 3 of every month at 09:00 and 17:30", agent.schedule_summary

    stub_replies({ name: "Queue", instructions: "Look", trigger: "schedule", frequency: "minutes", time_of_day: "09:00", day_of_week: 1,
      day_of_month: 40, interval_minutes: 20, watch_preset: "", project_id: nil, connection_ids: [], delivery: "email" }.to_json)
    agent = Agent::Draft.new(@user, "Check the queue every twenty minutes").to_agent
    assert_equal [ "Every 20 minutes", 1 ], [ agent.schedule_summary, agent.day_of_month ]
  end

  test "only what the person could pick survives" do
    others = connect_fake_tools(users(:mike_acme))
    stub_replies({ name: "X", instructions: "Y", trigger: "outlook", frequency: "yearly", time_of_day: "25:00", day_of_week: 9,
      watch_preset: "gmail", project_id: 999_999, connection_ids: [ others.id ], delivery: "teams_channel" }.to_json)

    agent = Agent::Draft.new(@user, "Do something").to_agent

    assert_equal "manual", agent.trigger
    assert_empty agent.connection_ids
    assert_nil agent.project_id
    assert_nil agent.watch_preset
    assert_equal "email", agent.delivery
    assert agent.valid?
  end

  test "a watch is suggested only through a connected preset" do
    stub_replies({ name: "Inbox", instructions: "Summarize", trigger: "watch", frequency: "daily", time_of_day: "09:00", day_of_week: 1,
      watch_preset: "gmail", project_id: nil, connection_ids: [], delivery: "email" }.to_json)

    assert_equal "manual", Agent::Draft.new(@user, "Sum up what arrives in Gmail").to_agent.trigger
  end

  test "the call is charged to the person" do
    stub_replies({ name: "X", instructions: "Y", trigger: "manual", frequency: "daily", time_of_day: "09:00", day_of_week: 1,
      watch_preset: "", project_id: nil, connection_ids: [], delivery: "none" }.to_json, cost: 1.002)

    assert_difference -> { @user.account.credit_charges.where(user: @user).count }, 1 do
      Agent::Draft.new(@user, "Do something").to_agent
    end
  end

  test "an empty description or a failed call explains itself" do
    assert_raises(Agent::Draft::Failed) { Agent::Draft.new(@user, "  ").to_agent }

    stub_replies RubyLLM::RateLimitError.new(nil)
    error = assert_raises(Agent::Draft::Failed) { Agent::Draft.new(@user, "Do something").to_agent }
    assert_match "Couldn’t write a draft", error.message
  end

  test "a person past their monthly budget is told where the limit is raised" do
    @user.account.update!(member_credit_budget: 60)
    stub_replies "Long", cost: 1
    @user.chats.start("Hello", model: ChatModel.default_for(@user)).tap { respond(it) }

    error = assert_raises(Agent::Draft::Failed) { Agent::Draft.new(@user, "Do something").to_agent }
    assert_match "reached your monthly credit limit", error.message
    assert_match "Billing page", error.message
  end
end
