require "test_helper"

class TeamsAgentQuestionsTest < ActionDispatch::IntegrationTest
  include TeamsBotTestHelper

  setup do
    within_account accounts(:acme)
    @agent = agents(:daily_summary)
    @agent.update!(project: projects(:budget))
    @place = accounts(:acme).create_teams_place!(tenant_id: "tenant-acme", name: "Acme Inc.", added_by: users(:amy_acme))
    perform_enqueued_jobs { TeamsBot.receive TeamsBot::Activity.new(mention("Anyone here?", from: { id: "29:john", name: "John Smith" })) }
  end

  test "the owner who added Teams picks the agent with a button, or starts a new one that answers there" do
    sign_in_as identities(:amy)

    get decisions_path
    assert_select ".decision .approval__request", "Which agent should answer in Teams?"
    assert_select ".decision .question__option", 2
    assert_select ".decision a.question__option[href=?]", new_agent_path(answer_in_teams: 1), text: /New agent/

    perform_enqueued_jobs do
      post chat_tool_call_answer_path(@place.reload.question, @place.question.undecided_tool_calls.sole),
        params: { question_id: @place.question.pending_questions.sole.id, answer: { answer: @agent.id.to_s } }
    end

    assert_equal @agent, @place.reload.agent
    get decisions_path
    assert_select ".decision", count: 0
  end

  test "nobody else is asked" do
    sign_in_as identities(:mike)

    get decisions_path
    assert_select ".decision", count: 0
  end
end
