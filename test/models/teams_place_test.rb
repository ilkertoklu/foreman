require "test_helper"

class TeamsPlaceTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper, ActionMailer::TestHelper, TeamsBotTestHelper

  setup do
    @agent = agents(:daily_summary)
    @agent.update!(project: projects(:budget))
    @place = accounts(:acme).create_teams_place!(tenant_id: "tenant-acme", name: "Acme", agent: @agent, added_by: users(:amy_acme))
  end

  test "a channel chosen again is the same channel, under the name it was chosen with" do
    channel = @place.channels.choose("T1|19:d@thread.tacv2|Support › General")
    channel.update!(agent: @agent)

    again = @place.channels.choose("T1|19:d@thread.tacv2|Support › Announcements")
    assert_equal [ channel, "Support › Announcements" ], [ again, again.name ]
  end

  test "a mention in a channel is answered by the place's agent, as a run of its own that its team reads, with only the answer's text" do
    stub_replies "There are three open tickets."

    perform_enqueued_jobs { receive mention("What are the open tickets?") }

    run = @agent.runs.sole
    assert run.triggered_by_teams_mention?
    assert_equal @agent.creator, run.creator
    assert_equal "Alex Carter: What are the open tickets?", run.messages.questions.sole.content
    assert_equal "There are three open tickets.", teams_texts.last
    assert_equal [ "19:general@thread.tacv2;messageid=1", "activity-1" ], @teams_messages.last.values_at("conversation", "replyToId")
    assert run.accessible_to?(users(:amy_acme))
    assert_not_includes users(:mike_acme).chats, run
    assert_no_enqueued_emails
  end

  test "a mention later in the same thread joins its conversation; another thread starts another" do
    perform_enqueued_jobs do
      receive mention("First question")
      receive mention("Second question", id: "activity-2")
      receive mention("Another topic", conversation: "19:general@thread.tacv2;messageid=9", id: "activity-3")
    end

    assert_equal [ [ "Alex Carter: First question", "Alex Carter: Second question" ], [ "Alex Carter: Another topic" ] ],
      @agent.runs.reorder(:id).map { it.messages.questions.order(:id).pluck(:content) }
  end

  test "a paused agent answers neither a new mention nor one in a thread it already runs" do
    perform_enqueued_jobs { receive mention("First question") }
    run = @agent.runs.sole
    @agent.pause_by users(:amy_acme)

    assert_no_difference -> { Chat.count }, -> { Message.count } do
      perform_enqueued_jobs do
        receive mention("Second question", id: "activity-2")
        receive mention("Another topic", conversation: "19:general@thread.tacv2;messageid=9", id: "activity-3")
      end
    end

    assert_equal [ "Alex Carter: First question" ], run.messages.questions.pluck(:content)
    assert_equal [ "I can’t answer right now. Ask again in a little while." ] * 2, teams_texts.last(2)
  end

  test "a message that doesn't mention the app is left alone" do
    perform_enqueued_jobs { receive mention("Hello", entities: []) }

    assert_empty @agent.runs
    assert_empty teams_texts
  end

  test "a channel given to another agent is answered by that one" do
    other = agents(:github_triage)
    other.update!(project: projects(:budget))
    @place.channels.create!(channel_id: "19:support@thread.tacv2", name: "Support › General", agent: other)

    perform_enqueued_jobs { receive mention("What’s the status?", conversation: "19:support@thread.tacv2;messageid=5", channelData: { channel: { id: "19:support@thread.tacv2" } }) }

    assert_equal 1, other.runs.count
    assert_empty @agent.runs
  end

  test "a change the agent wants waits for its team, and the thread hears the answer once it's approved" do
    connect_fake_tools(@agent.creator)
    @agent.update!(connection_ids: @agent.creator.connections.ids)
    stub_replies tool_call(:fake_tools_create_ticket, title: "Invoice", body: "Atlas Grocers"), "Ticket opened."

    perform_enqueued_jobs { receive mention("Open a ticket for the invoice") }

    run = @agent.runs.sole
    assert run.waiting_for_approval?
    assert_equal "This step is waiting for the team’s approval. Once it’s approved, I’ll write the answer here.", teams_texts.last
    assert_includes users(:amy_acme).pending_decisions.map { it.message.chat }, run

    perform_enqueued_jobs { run.decide run.undecided_tool_calls.sole, approved: true, by: users(:amy_acme) }
    assert_equal "Ticket opened.", teams_texts.last
  end

  test "with no agent, the asker hears so at most once a day, and the owner is asked once which agent answers" do
    @place.update!(agent: nil)

    perform_enqueued_jobs do
      receive mention("Anyone here?")
      receive mention("Still nobody?", id: "activity-2")
      receive mention("I have a question too", from: { id: "29:zoe", name: "Zoe" }, id: "activity-3")
    end

    assert_equal 2, teams_texts.count { it.start_with?("There’s no agent here yet.") }
    assert_match "(http://example.com/1000001/account/apps#teams)", teams_texts.first
    decision = Decision::Queue.new(users(:amy_acme)).sole
    assert_equal :question, decision.kind
    assert_equal "Which agent should answer in Teams?", decision.summary
    assert_equal "Teams · Acme", decision.source_name
    assert_empty Decision::Queue.new(users(:mike_acme)).to_a

    travel 1.day + 1.minute do
      perform_enqueued_jobs { receive mention("Nobody tomorrow either?", id: "activity-4") }
    end
    assert_equal 3, teams_texts.count { it.start_with?("There’s no agent here yet.") }
    assert_equal 1, Decision::Queue.new(users(:amy_acme)).size
  end

  test "the owner who added the app decides who answers, or the longest-standing owner once they can't" do
    amy, mike = users(:amy_acme), users(:mike_acme)
    mike.owner!
    @place.update_columns agent_id: nil, added_by_id: mike.id
    assert_equal mike, owner_asked_who_answers

    mike.update!(deactivated_at: Time.current)
    assert_equal amy, owner_asked_who_answers

    @place.update_column :added_by_id, users(:zoe_globex).id
    assert_equal amy, owner_asked_who_answers

    amy.member!
    assert_nil owner_asked_who_answers
  end

  test "picking an agent in Decisions makes it answer there, without asking the model" do
    @place.update!(agent: nil)
    perform_enqueued_jobs { receive mention("Anyone here?") }
    chat = @place.reload.question
    call = chat.undecided_tool_calls.sole
    question = Chat::ServerQuestion.new(call, chat: chat)
    assert_equal({ @agent.id.to_s => @agent.name, "new" => "New agent" }, question.choices)

    perform_enqueued_jobs { question.answer({ "answer" => @agent.id.to_s }, question_id: question.question.id, by: users(:amy_acme)) }

    assert_equal @agent, @place.reload.agent
    assert chat.reload.idle?
    assert_match @agent.name, call.reload.result.content
    assert_empty Decision::Queue.new(users(:amy_acme)).to_a
  end

  test "an agent picked anywhere else answers the waiting question too" do
    @place.update!(agent: nil)
    perform_enqueued_jobs { receive mention("Anyone here?") }

    newcomer = users(:amy_acme).agents.create!(name: "Teams answerer", instructions: "Answer questions.", project: projects(:budget))
    perform_enqueued_jobs { assert @place.reload.answer_with(newcomer) }

    assert_empty Decision::Queue.new(users(:amy_acme)).to_a
    assert_equal newcomer, @place.reload.agent
  end

  test "only an agent shared in a project can answer" do
    assert_not @place.answer_with(agents(:invoices))
    assert @place.errors.key?(:agent)
  end

  test "with other companies turned off, someone from another company gets no reply" do
    @place.update!(answers_other_companies: false)
    tenants = { "29:alex" => "tenant-other", "29:zoe" => "tenant-acme" }
    @stubs.get(%r{\A/emea/v3/conversations/[^/]+/members/[^/]+\z}) { |env| json_response tenantId: tenants.fetch(CGI.unescape(env.url.path.split("/").last)) }

    perform_enqueued_jobs do
      receive mention("A question from outside")
      receive mention("A question from inside", from: { id: "29:zoe", name: "Zoe" }, id: "activity-2")
    end

    assert_equal [ "Zoe: A question from inside" ], @agent.runs.flat_map { it.messages.questions.pluck(:content) }
  end

  private
    def receive(activity)
      TeamsBot.receive TeamsBot::Activity.new(activity)
    end

    def owner_asked_who_answers
      @place.update_column :question_id, nil
      receive mention("Anyone here?", id: SecureRandom.uuid)
      @place.reload.question&.creator
    end
end
