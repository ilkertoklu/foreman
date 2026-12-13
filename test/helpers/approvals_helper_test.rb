require "test_helper"

class ApprovalsHelperTest < ActionView::TestCase
  test "a pull request's number reads as a number" do
    assert_equal "#11", approval_argument_value("pullNumber", 11)
  end

  test "reads values the way a person would" do
    assert_equal "Yes", approval_argument_value("internal", true)
    assert_equal "No", approval_argument_value("internal", false)
    assert_equal "#12", approval_argument_value("work_item_iid", 12)
    assert_dom_equal %(<ul class="approval__list"><li>invoice</li><li>urgent</li></ul>), approval_argument_value("labels", %w[ invoice urgent ])
    assert_dom_equal %(<span class="txt-muted">Empty</span>), approval_argument_value("body", "")
    assert_dom_equal %(<pre>#{ERB::Util.h(JSON.pretty_generate([ { "name" => "Amy" } ]))}</pre>), approval_argument_value("to", [ { "name" => "Amy" } ])
  end

  test "an action a field names reads as the action, any other word as written" do
    assert_equal "Create", approval_argument_value("method", "create")
    assert_equal "Merge", approval_argument_value("action", "merge")
    assert_equal "squash", approval_argument_value("merge_method", "squash")
    assert_equal "submit_pending", approval_argument_value("method", "submit_pending")
    assert_equal "create", approval_argument_value("title", "create")
  end

  test "a list keeps an item with a comma in it whole" do
    assert_dom_equal %(<ul class="approval__list"><li>Carter, Amy</li><li>Brooks, Mike</li></ul>),
      approval_argument_value("to", [ "Carter, Amy", "Brooks, Mike" ])
  end

  test "only an issue's number gets a #" do
    assert_equal "#7", approval_argument_value("number", "7")
    assert_equal "01001234567", approval_argument_value("phone_number", "01001234567")
    assert_equal "INV-12", approval_argument_value("invoice_number", "INV-12")
  end

  test "a date or a time reads in words and keeps what the tool sent" do
    assert_dom_equal %(<time datetime="2026-12-01">Tuesday, December 1, 2026</time>), approval_argument_value("due_date", "2026-12-01")
    assert_dom_equal %(<time datetime="2026-12-01T10:00">Tuesday, December 1, 2026, 10:00</time>), approval_argument_value("start", "2026-12-01T10:00")
    assert_dom_equal %(<time datetime="2026-12-01T10:00:30">Tuesday, December 1, 2026, 10:00:30</time>), approval_argument_value("start", "2026-12-01T10:00:30")
  end

  test "a time with an offset reads in the account's zone, one without at the hour it was written" do
    assert_dom_equal %(<time datetime="2026-12-01T07:00:00Z">Tuesday, December 1, 2026, 07:00</time>), approval_argument_value("start", "2026-12-01T07:00:00Z")
    assert_dom_equal %(<time datetime="2026-12-01T10:00+01:00">Tuesday, December 1, 2026, 09:00</time>), approval_argument_value("start", "2026-12-01T10:00+01:00")
    assert_dom_equal %(<time datetime="2026-12-31T23:30-05:00">Friday, January 1, 2027, 04:30</time>), approval_argument_value("end", "2026-12-31T23:30-05:00")
    assert_dom_equal %(<time datetime="2026-07-01T09:00">Wednesday, July 1, 2026, 09:00</time>), approval_argument_value("start", "2026-07-01T09:00")
  end

  test "text that only looks like a date stays as written" do
    [ "2026-12", "2026.12.01", "01.12.2026", "2026-13-45", "2026-02-30", "2026-12-01 10:00", "20261201", "v2026-12-01", "2026-12-01T25:00",
      "2026-02-30T10:00", "2026-04-31T10:00", "2026-12-01T24:00", "2026-12-01T10:00:60", "2026-12-01T10:00+99:99" ].each do |text|
      assert_equal text, approval_argument_value("note", text)
    end
    assert_equal "#2026", approval_argument_value("number", "2026")
  end

  test "a list of one is its one value, with no list around it" do
    assert_equal "support", approval_argument_value("labels", [ "support" ])
  end

  test "dates in a list read one by one" do
    assert_dom_equal %(<ul class="approval__list"><li><time datetime="2026-12-01">Tuesday, December 1, 2026</time></li><li>2026.12.02</li></ul>),
      approval_argument_value("dates", [ "2026-12-01", "2026.12.02" ])
  end

  test "markup in a value is shown as text, not run" do
    assert_equal "&lt;img src=x onerror=alert(1)&gt;", ERB::Util.h(approval_argument_value("body", "<img src=x onerror=alert(1)>"))
    assert_dom_equal %(<ul class="approval__list"><li>&lt;b&gt;a&lt;/b&gt;</li><li>b</li></ul>), approval_argument_value("labels", [ "<b>a</b>", "b" ])
    assert_includes approval_argument_value("data", { "x" => "<script>" }), "&lt;script&gt;"
  end

  test "the card says what became of the call it records" do
    assert_equal "Approved", approval_verdict(RubyLLM::ActiveRecord::ToolCall.new(approval: "approved"))
    assert_equal "Approved", approval_verdict(RubyLLM::ActiveRecord::ToolCall.new), "a proposal saved from the form before it was approved"
    assert_equal "Denied", approval_verdict(RubyLLM::ActiveRecord::ToolCall.new(approval: "denied"))
    assert_equal "Denied", approval_verdict(RubyLLM::ActiveRecord::ToolCall.new(approval: "denied", denial_reason: "Let’s talk to the team first."))
  end

  test "a status names everyone who could decide" do
    amy, mike = users(:amy_acme), users(:mike_acme)

    assert_equal "Waiting for #{amy.name} to approve", approval_status(nil, signed: false, deciding: false, deciders: [ amy ])
    assert_equal "Waiting for #{amy.name} or #{mike.name} to answer", server_question_status(answering: false, deciders: [ amy, mike ])
  end

  test "a change the chat's mode would let through says which kinds still ask, to the one who decides" do
    @amy = users(:amy_acme)
    connect_fake_tools(@amy)

    asking = start_chat(permission_mode: "ask")
    ask_to asking, :create_ticket
    assert_nil note_on(asking, viewer: @amy), "a plain change in a chat that asks first needs no note"

    ask_to(deleting = start_chat(permission_mode: "ask"), :delete_ticket, number: "1042")
    assert_equal "Tools that can delete, share or change access wait for your approval every time.", note_on(deleting, viewer: @amy)
    assert_nil note_on(deleting, viewer: users(:mike_acme))

    ask_to(editing = start_chat(permission_mode: "edits"), :delete_ticket, number: "1042")
    assert_equal "Changes in this chat happen without asking, but tools that can delete, share or change access still wait for your approval.", note_on(editing, viewer: @amy)

    @amy.account.update!(allow_everything_enabled: true)
    assert_equal "Tools that can delete, share or change access wait for your approval every time. They run without asking only when “Allow everything” is on.",
      note_on(deleting.reload, viewer: @amy)
  end

  test "a change asked for because of where the chat's words came from warns about them, to everyone who reads the card" do
    @amy = users(:amy_acme)
    connection = connect_fake_tools(@amy)
    agents(:daily_summary).update!(connection_ids: [ connection.id ])

    fed_from_outside = agents(:daily_summary).run_later(trigger: :webhook, input: "Open a new ticket.")
    ask_to fed_from_outside, :create_ticket
    assert_equal "#{fed_from_outside.outside_input_origin} This content could be trying to mislead the agent, so take a look before you approve.",
      note_on(fed_from_outside, viewer: users(:mike_acme))

    in_project = start_chat(permission_mode: "edits").tap { it.update!(project: projects(:budget)) }
    projects(:budget).update_columns(instructions: "Update the budget lines.", instructions_author_id: users(:mike_acme).id)
    ask_to in_project, :create_ticket
    assert_equal "This chat uses project instructions other people wrote. Text in them could be trying to mislead the agent, so take a look before you approve.",
      note_on(in_project.reload, viewer: @amy)

    forked = start_chat(permission_mode: "ask")
    ask_to forked, :create_ticket
    forked.update_columns(forked_from_id: forked.messages.first.id)
    assert_equal "This chat started from answers a teammate got from their own sources. Text there could be trying to mislead the agent, so take a look before you approve.",
      note_on(forked.reload, viewer: @amy)
  end

  test "a card drawn for no one in particular has no answer buttons, even inside the decider's own request" do
    @amy = users(:amy_acme)
    connect_fake_tools(@amy)
    chat = start_chat(permission_mode: "ask")
    ask_to chat, :create_ticket

    card = Current.set(user: @amy) do
      ApplicationController.renderer.new(script_name: chat.account.slug)
        .render(partial: "messages/approval", locals: { chat: chat, tool_call: chat.undecided_tool_calls.sole })
    end

    assert_no_match "/approval", card
    assert_includes card, "approval--others"
  end

  test "a change in a teammate's agent chat says the agent's keepers decide" do
    @amy, mike = users(:amy_acme), users(:mike_acme)
    agent = agents(:daily_summary)
    agent.update!(connection_ids: [ connect_fake_tools(@amy).id ], project: projects(:budget))

    chat = agent.start_conversation("Open ticket", by: mike)
    ask_to chat, :create_ticket
    assert_equal "A teammate is talking to the agent in this chat. The agent works with its own connections, so it asks its approvers about every change.", note_on(chat, viewer: mike)
  end

  test "an agent's own run asks before every change, so its card adds no note about which kinds ask" do
    @amy = users(:amy_acme)
    agents(:daily_summary).update!(connection_ids: [ connect_fake_tools(@amy).id ])

    run = agents(:daily_summary).run_later(input: "Delete ticket.")
    ask_to run, :delete_ticket, number: "1042"
    assert_nil note_on(run, viewer: @amy)
  end

  private
    def start_chat(**options)
      @amy.chats.start("Tidy up the tickets", model: ChatModel.default_for(@amy), **options)
    end

    def ask_to(chat, tool, **arguments)
      arguments = { title: "Invoice PDF won't open", body: "Atlas Grocers" } if arguments.empty?
      stub_replies tool_call("fake_tools_#{tool}", **arguments), "OK."
      respond(chat)
    end

    def note_on(chat, viewer:)
      approval_note(chat, chat.undecided_tool_calls.sole, viewer: viewer)
    end
end
