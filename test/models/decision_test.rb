require "test_helper"

class DecisionTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @user = users(:dana_globex)
  end

  test "a person's pending decisions come from their chats and their agents' runs, oldest first, and are nobody else's" do
    assert_equal chats(:ticket_request, :support_tickets_run, :weekly_report_run), @user.pending_decisions.map { it.message.chat }
    assert_empty users(:zoe_globex).pending_decisions
  end

  test "a decided call is no longer pending" do
    decided = ruby_llm_tool_calls(:ticket_request)

    chats(:ticket_request).decide decided, approved: false

    assert_equal ruby_llm_tool_calls(:support_tickets_run, :weekly_report_run), @user.pending_decisions.to_a
  end

  test "a person decides in exactly the chats that name them as deciders" do
    amy, mike = users(:amy_acme), users(:mike_acme)
    shared, with_approver = agents(:daily_summary), agents(:github_triage)
    [ shared, with_approver ].each { it.update!(project: projects(:budget)) }
    with_approver.update_approvers [ mike ]
    chats = [
      amy.chats.start("Hello", model: ChatModel.default_for(amy)), shared.run_later, with_approver.run_later,
      shared.start_conversation("What’s open today?", by: mike), shared.start_conversation("Hi", by: amy)
    ]
    people = [ amy, mike, users(:customer_acme), users(:zoe_globex) ]

    assert_decides_as_named chats, people
    assert_equal [ mike ], chats.third.deciders.to_a
    assert_equal [ amy ], chats.fourth.deciders.to_a

    projects(:budget).update!(creator: amy, all_access: false)
    chats = Chat.find(chats.map(&:id))

    assert_decides_as_named chats, people
    assert_equal [ amy ], chats.third.deciders.to_a, "an approver who lost the project leaves it to the creator"
    assert_equal [ mike ], chats.fourth.deciders.to_a, "someone who lost the agent's project decides in their own chat"
  end

  test "what the change acts on comes first, the rest in the tool's order" do
    fields = Decision.fields_of({ "body" => "Note", "internal" => true, "work_item_iid" => 12, "title" => "New" })

    assert_equal %w[ work_item_iid title body internal ], fields.map(&:second)
    assert_equal [ "Work item", "Title", "Body", "Internal" ], fields.map(&:first)
  end

  test "names a known field, reads an unknown one word by word, and shows one it can't read as written" do
    assert_equal "Subject", Decision.argument_label("subject")
    assert_equal "Due on", Decision.argument_label("due_on")
    assert_equal "Assignee ID", Decision.argument_label("assignee_id")
    assert_equal "Item type", Decision.argument_label("itemType")
    assert_equal "customfield_10020", Decision.argument_label("customfield_10020")
    assert_equal "From", Decision.argument_label("from")
    assert_equal "Purchase ID", Decision.argument_label("purchase_id")
  end

  test "a pull request merge reads in words, with the pull request's number first" do
    fields = Decision.fields_of({ "owner" => "example", "repo" => "shop", "pullNumber" => 11, "merge_method" => "squash",
      "commit_title" => "Fix the total", "expectedHeadSha" => "ec415f80" })

    assert_equal [ "Pull number", "Owner", "Repo", "Merge method", "Commit title", "Expected head SHA" ], fields.map(&:first)
  end

  test "two fields that would read alike also show the tool's names for them" do
    assert_equal [ "Title", "Body (body)", "Body (text)" ], Decision.fields_of({ "body" => "Body", "text" => "Summary", "title" => "New" }).map(&:first)
  end

  test "input that isn't a set of named fields has no fields to show" do
    assert_empty Decision.fields_of(RubyLLM::ActiveRecord::ToolCall.new(arguments: [ "a", "b" ]).arguments)
    assert_empty Decision.fields_of(RubyLLM::ActiveRecord::ToolCall.new(arguments: "text").arguments)
  end

  test "the kind comes from the tool's name, without its connection's prefix" do
    chat = chats(:ticket_request)
    call = ->(name) { RubyLLM::ActiveRecord::ToolCall.new(name: name) }

    assert_equal :change, Decision.kind_for(call.("fake_tools_create_ticket"), chat: chat)
    assert_equal :draft, Decision.kind_for(call.("fake_tools_send_draft"), chat: chat)
    assert_equal :draft, Decision.kind_for(call.("fake_tools_reply_to_message"), chat: chat)
    assert_equal :draft, Decision.kind_for(call.("gitlab_save_note"), chat: chat)
    assert_equal :question, Decision.kind_for(call.("ask_person"), chat: chat)
    assert_equal :change, Decision.kind_for(call.("fake_tools_ask_person"), chat: chat)
    assert_equal :change, Decision.kind_for(call.("propose_agent"), chat: chat)
  end

  test "only a draft's text is the part a person may edit, and only when there is text" do
    chat = chats(:ticket_request)
    call = ->(name, arguments) { RubyLLM::ActiveRecord::ToolCall.new(name: name, arguments: arguments) }

    assert_equal "body", Decision.draft_text_key(call.("fake_tools_send_message", { "to" => "mark@example.com", "subject" => "Decisions", "body" => "Hello" }), chat: chat)
    assert_equal "message", Decision.draft_text_key(call.("fake_tools_post_message", { "channel" => "general", "message" => "Hello" }), chat: chat)
    assert_nil Decision.draft_text_key(call.("fake_tools_send_message", { "to" => "mark@example.com", "body" => "" }), chat: chat)
    assert_nil Decision.draft_text_key(call.("fake_tools_send_draft", { "id" => "42", "subject" => "Decisions" }), chat: chat)
    assert_nil Decision.draft_text_key(call.("fake_tools_create_ticket", { "title" => "New", "body" => "Note" }), chat: chat)
  end

  test "a decision says where it comes from, what it does and to what" do
    decision = Decision.new(ruby_llm_tool_calls(:support_tickets_run))

    assert_equal [ :change, "Change", "Open a support ticket", "Agent", "Open ticket", "Password reset email isn't arriving" ],
      [ decision.kind, decision.kind_label, decision.source_name, decision.origin, decision.summary, decision.target ]
    assert_equal chats(:support_tickets_run), decision.chat
  end

  test "a target gets a # only when it is an issue's number" do
    target = ->(arguments) { Decision.new(RubyLLM::ActiveRecord::ToolCall.new(name: "fake_tools_create_ticket", arguments: arguments, message: messages(:ticket_request_call))).target }

    assert_equal "#12", target.({ "work_item_iid" => 12 })
    assert_equal "#7", target.({ "number" => "7" })
    assert_equal "#11", target.({ "owner" => "example", "repo" => "shop", "pullNumber" => 11 })
    assert_equal "#9", target.({ "issue_number" => 9, "title" => "Bug" })
    assert_equal "0100 000 00 00", target.({ "phone_number" => "0100 000 00 00", "number" => "0100 000 00 00" })
    assert_equal "a@b.example, c@d.example", target.({ "to" => [ "a@b.example", "c@d.example" ] })
    assert_nil target.([ "New" ])
    assert_nil target.("New")
    long = "The total for a credit top-up shows up wrong in the payments list and needs to be fixed"
    assert_equal long, target.({ "title" => long }), "the open decision shows the whole target; a queue row clips it itself"
  end

  test "a proposed agent is named by the agent it would set up, never by its project's id" do
    stub_replies tool_call(:propose_agent, name: "Invoice reminder", instructions: "List the overdue invoices.", project_id: projects(:globex_hq).id), "OK."
    chat = @user.chats.start("Remind me about invoices", model: ChatModel.default_for(@user)).tap { respond(it) }
    decision = Decision.new(chat.undecided_tool_calls.sole)

    assert_equal [ "Set up the “Invoice reminder” agent", nil ], [ decision.summary, decision.target ]
  end

  test "the queue reads what each row shows without a query per row" do
    stub_replies tool_call(:ask_person, question: "Which price should I use?", recommended: 0, options: [ { label: "List price" }, { label: "Discounted price" } ]), "OK."
    @user.chats.start("Quote for Atlas", model: ChatModel.default_for(@user)).tap { respond(it) }
    queue = Decision::Queue.new(@user).tap(&:decisions)

    assert_equal 4, queue.size
    assert_no_queries { queue.each { [ it.summary, it.kind_label, it.source_name, it.origin, it.target, it.question&.answer_by ] } }
  end

  test "a snoozed decision waits at the end of the queue for an hour, then takes its place again" do
    first, second, third = chats(:ticket_request, :support_tickets_run, :weekly_report_run)
    Decision::Queue.new(@user).first.snooze(by: @user)

    queue = Decision::Queue.new(@user)
    assert_equal [ second, third, first ], queue.map(&:chat)
    assert queue.to_a.last.snoozed?
    assert_equal [ second, third ], queue.now.map(&:chat), "only what isn't snoozed waits now"
    assert_equal 2, @user.decisions_waiting_count, "the count the bar shows, counted without loading the queue"

    travel Decision::Snooze::DURATION + 1.minute do
      assert_equal [ first, second, third ], Decision::Queue.new(@user).map(&:chat)
      assert_equal 3, @user.decisions_waiting_count
    end
  end

  test "snoozing tells the person's pages the new count" do
    count = ->(args) { args.first == "#{@user.to_gid_param}:decisions" }

    assert_enqueued_with(job: Turbo::Streams::ActionBroadcastJob, args: count) { Decision::Queue.new(@user).first.snooze(by: @user) }
  end

  test "when a snooze runs out, the person's pages hear the new count from the server, without a reload" do
    freeze_time
    count = ->(args) { args.first == "#{@user.to_gid_param}:decisions" }
    Decision::Queue.new(@user).first.snooze(by: @user)

    travel Decision::Snooze::DURATION do
      assert_enqueued_with(job: Turbo::Streams::ActionBroadcastJob, args: count) { perform_enqueued_jobs(only: Decision::Snooze::ReturnJob, at: Time.current) }
      assert_equal 3, Decision::Queue.new(@user).now.size
    end
  end

  test "a snooze pushed back stays quiet when its first hour runs out" do
    freeze_time
    decision = Decision::Queue.new(@user).first
    decision.snooze(by: @user)
    travel(30.minutes) { decision.snooze(by: @user) }

    travel Decision::Snooze::DURATION do
      assert_no_enqueued_jobs(only: Turbo::Streams::ActionBroadcastJob) { perform_enqueued_jobs(only: Decision::Snooze::ReturnJob, at: Time.current) }
      assert_equal 2, Decision::Queue.new(@user).now.size
    end
  end

  test "a snooze is the person's own" do
    Decision::Queue.new(@user).first.snooze(by: users(:zoe_globex))

    assert_not Decision::Queue.new(@user).first.snoozed?
  end

  test "once the picked decision is decided, the queue moves on to the one after it" do
    first, second, third = chats(:ticket_request, :support_tickets_run, :weekly_report_run)
    decided = second.undecided_tool_calls.sole

    second.decide decided, approved: false
    queue = Decision::Queue.new(@user)

    assert_equal third, queue.pick(decided.id).chat
    assert_equal first, queue.pick(nil).chat
    assert_equal first, queue.pick(third.undecided_tool_calls.sole.id + 1000).chat
  end

  test "a named decision is picked from whichever list it is in, and a skip stays in that list" do
    first, second, third = chats(:ticket_request, :support_tickets_run, :weekly_report_run)
    Decision::Queue.new(@user).first.snooze(by: @user)
    queue = Decision::Queue.new(@user)
    put_off = first.undecided_tool_calls.sole

    assert_equal first, queue.pick(put_off.id).chat
    assert_equal "snoozed", queue.view_of(queue.pick(put_off.id))
    assert_equal third, queue.pick(third.undecided_tool_calls.sole.id, view: "snoozed").chat
    assert_equal "now", queue.view_of(queue.pick(third.undecided_tool_calls.sole.id, view: "snoozed"))
    assert_equal second, queue.pick(nil).chat
    assert_equal first, queue.pick(nil, view: "snoozed").chat
    assert_equal second, queue.after(queue.pick(third.undecided_tool_calls.sole.id)).chat
    assert_nil queue.after(queue.pick(put_off.id))
  end

  test "deciding tells the person's other pages, and so does a new decision" do
    chat = chats(:ticket_request)
    count = ->(args) { args.first == "#{@user.to_gid_param}:decisions" }
    queue = ->(args) { args.first == "#{@user.to_gid_param}:decision_queue" }

    assert_enqueued_with(job: Turbo::Streams::ActionBroadcastJob, args: count) do
      assert_enqueued_with(job: Turbo::Streams::BroadcastStreamJob, args: queue) { chat.decide chat.undecided_tool_calls.sole, approved: false }
    end
    stub_replies tool_call(:fake_tools_create_ticket, title: "New", body: "Note"), "OK."
    assert_enqueued_with(job: Turbo::Streams::ActionBroadcastJob, args: count) { respond agents(:weekly_report).run_later }
  end

  test "the new count replaces every place a page shows it, the wide bar and the phone's bar alike" do
    streams = capture_turbo_stream_broadcasts([ @user, :decisions ]) { perform_enqueued_jobs { Decision.broadcast_to(@user) } }

    assert_equal [ ".decisions-count" ], streams.map { it["targets"] }
    assert_includes streams.sole.to_html, "3<span class=\"visually-hidden\"> decisions waiting</span>"
  end

  test "deleting a waiting chat, or saving its proposed agent from the form, tells the person's pages too" do
    count = ->(args) { args.first == "#{@user.to_gid_param}:decisions" }

    assert_enqueued_with(job: Turbo::Streams::ActionBroadcastJob, args: count) { chats(:ticket_request).destroy! }

    chat = @user.chats.start("Remind me about invoices every Monday", model: ChatModel.default_for(@user))
    stub_replies tool_call(:propose_agent, name: "Invoice reminder", instructions: "List the overdue invoices."), "OK."
    respond(chat)
    proposal = Agent::Proposal.new(chat.undecided_tool_calls.sole)

    assert_enqueued_with(job: Turbo::Streams::ActionBroadcastJob, args: count) { proposal.adopt agents(:weekly_report) }
  end

  test "a person leaving with a waiting chat broadcasts nothing" do
    assert_no_enqueued_jobs(only: Turbo::Streams::ActionBroadcastJob) { @user.destroy! }
  end

  test "a change waiting for approval is undecided until someone decides it, and remembers who did" do
    call = ruby_llm_tool_calls(:ticket_request)
    assert_includes Decision.undecided_tool_calls, call
    assert Decision.new(call).pending?
    assert Decision.new(call).awaiting?
    assert_not Decision.new(call).decided?

    chats(:ticket_request).decide call, approved: false, by: users(:dana_globex)

    assert_not_includes Decision.undecided_tool_calls, call
    decision = Decision.new(call.reload)
    assert decision.denied?
    assert decision.decided?
    assert decision.signed?
    assert_equal users(:dana_globex), decision.decided_by
  end

  test "a question a server asks waits until it has a response" do
    call = RubyLLM::ActiveRecord::ToolCall.new(name: "fake_tools_create_ticket", mcp_state: { "requests" => [ { "id" => "1" } ] })
    assert Decision.new(call).question_unanswered?
    assert Decision.new(call).server_question_waiting?
    assert Decision.new(call, chat: chats(:ticket_request)).awaiting?

    call.mcp_state = { "requests" => [ { "id" => "1", "response" => { "action" => "accept" } } ] }
    assert_not Decision.new(call).server_question_waiting?
  end

  test "a question the agent itself asks is never taken for a server's" do
    asked = Decision.new(RubyLLM::ActiveRecord::ToolCall.new(name: Chat::AskPersonTool.tool_name, mcp_state: { "requests" => [ { "id" => "1" } ] }))

    assert asked.asked_person?
    assert_not asked.server_question_waiting?
    assert_not asked.signed?
  end

  private
    def assert_decides_as_named(chats, people)
      chats.product(people).each do |chat, person|
        assert_equal chat.deciders.include?(person), person.decidable_chats.include?(chat), "#{chat.title} / #{person.name}"
      end
    end
end
