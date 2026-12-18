require "test_helper"

class Chat::PermissionsTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @user = users(:amy_acme)
    @connection = connect_fake_tools(@user)
    @chat = start_chat
  end

  test "a tool allowed for this chat runs without asking here, and asks again in another chat" do
    ask_to @chat, :create_ticket
    stub_replies "Opened it."
    allowed = @chat.undecided_tool_calls.sole
    @chat.decide allowed, approved: true, in_chat: true
    perform_enqueued_jobs

    assert_equal "remembered", allowed.reload.approval

    @chat.post "Open one more"
    ask_to @chat, :create_ticket
    assert_equal 2, fake_tools.calls.size
    assert @chat.reload.idle?

    other = start_chat
    ask_to other, :create_ticket
    assert other.reload.waiting_for_approval?
    assert_equal 2, fake_tools.calls.size
  end

  test "allowing a tool for the chat lets the same tool waiting beside it run too, approved by the same person" do
    stub_replies reply_with(tool_calls: [ tool_call(:fake_tools_create_ticket, title: "a", body: "b"), tool_call(:fake_tools_create_ticket, title: "c", body: "d") ]),
      "OK."
    respond(@chat)
    stub_replies "Both are open."
    first, second = @chat.undecided_tool_calls.order(:id).to_a

    assert_enqueued_with job: Chat::ResponseJob do
      @chat.decide first, approved: true, in_chat: true
    end
    perform_enqueued_jobs

    assert_equal %w[ a c ], fake_tools.calls.map { it[:arguments]["title"] }
    assert_equal %w[ remembered approved ], [ first, second ].map { it.reload.approval }
    assert_equal [ @user, @user ], [ first, second ].map { Decision.new(it).decided_by }
  end

  test "editing without asking runs changes, but deleting and sharing still ask" do
    fake_tools.tool("share_ticket", "Shares the ticket with a customer.", { number: :string }, title: "Share ticket", destructive: false) { "Shared." }
    @chat.update!(permission_mode: "edits")

    ask_to @chat, :create_ticket
    assert_equal [ "create_ticket" ], fake_tools.calls.map { it[:name] }

    @chat.post "Now delete it"
    ask_to @chat, :delete_ticket, number: "1042"
    assert @chat.reload.waiting_for_approval?
    @chat.decide @chat.undecided_tool_calls.sole, approved: false

    other = start_chat.tap { it.update!(permission_mode: "edits") }
    ask_to other, :share_ticket, number: "1042"
    assert other.reload.waiting_for_approval?
    assert_equal [ "create_ticket" ], fake_tools.calls.map { it[:name] }
  end

  test "deleting, sharing and changing access can't be allowed for the chat, and the same call waiting beside it still asks" do
    stub_replies reply_with(tool_calls: [ tool_call(:fake_tools_delete_ticket, number: "1042"), tool_call(:fake_tools_delete_ticket, number: "1045") ]),
      "OK."
    respond(@chat)
    first, second = @chat.undecided_tool_calls.order(:id).to_a

    assert Decision::Request.find_by!(tool_call: first).sensitive?
    assert_not @chat.allowable_in_chat?(Decision.new(first, chat: @chat))
    assert @chat.asks_every_time?(Decision.new(first, chat: @chat))

    @chat.decide first, approved: true, in_chat: true

    assert_equal "approved", first.reload.approval
    assert_equal "pending", second.reload.approval
  end

  test "an everyday change is marked as one the chat may allow" do
    ask_to @chat, :create_ticket
    tool_call = @chat.undecided_tool_calls.sole

    assert_not Decision::Request.find_by!(tool_call: tool_call).sensitive?
    assert @chat.allowable_in_chat?(Decision.new(tool_call, chat: @chat))
    assert_not @chat.asks_every_time?(Decision.new(tool_call, chat: @chat))
  end

  test "a reply settling while another one records the same waiting call still waits for approval" do
    ActiveSupport::Notifications.subscribed(another_reply_recording_first(@chat), "sql.active_record") { ask_to @chat, :create_ticket }

    assert @chat.waiting_for_approval?
    assert_equal 1, Decision::Request.where(tool_call: @chat.undecided_tool_calls).count
  end

  test "a call waiting since before calls were marked counts as a deletion" do
    ask_to @chat, :create_ticket
    tool_call = @chat.undecided_tool_calls.sole
    Decision::Request.where(tool_call: tool_call).delete_all

    assert_not @chat.allowable_in_chat?(Decision.new(tool_call, chat: @chat))
  end

  test "a tool named for sharing asks every time even when the server calls it harmless" do
    fake_tools.tool("share_ticket", "Shares the ticket with a customer.", { number: :string }, title: "Share ticket", destructive: false) { "Shared." }
    @chat.update!(permission_mode: "edits")

    ask_to @chat, :share_ticket, number: "1042"

    assert @chat.reload.waiting_for_approval?
    assert Decision::Request.find_by!(tool_call: @chat.undecided_tool_calls.sole).sensitive?
  end

  test "an everyday write whose server says nothing about destroying may be allowed for the chat, as most servers' writes" do
    fake_tools.tool("comment_ticket", "Comments on the ticket.", { number: :string, body: :string }, title: "Comment") { "Commented." }

    ask_to @chat, :comment_ticket, number: "1042", body: "Looking into it"
    tool_call = @chat.undecided_tool_calls.sole

    assert_not Decision::Request.find_by!(tool_call: tool_call).sensitive?
    assert @chat.allowable_in_chat?(Decision.new(tool_call, chat: @chat))
  end

  test "a tool its server says destroys asks every time whatever its name" do
    fake_tools.tool("close_ticket", "Closes the ticket and erases its history.", { number: :string }, title: "Close ticket", destructive: true) { "Closed." }
    @chat.update!(permission_mode: "edits")

    ask_to @chat, :close_ticket, number: "1042"

    assert @chat.reload.waiting_for_approval?
    assert Decision::Request.find_by!(tool_call: @chat.undecided_tool_calls.sole).sensitive?
  end

  test "a tool's name says it deletes, shares or changes access by whole words" do
    @chat.update!(permission_mode: "edits")
    tool = Struct.new(:name, :server_name, :read_only?)

    %w[ deleteFile remove_label trash_page discard_draft share_document createSharedLink invite_guest add_collaborator
        update_permissions add_team_member grant_access revoke_token set_visibility transfer_ownership update_role ].each do |name|
      assert @chat.asks_approval_for?(@connection, tool.new("fake_tools_#{name}", name, false)), "#{name} should ask"
    end
    %w[ create_issue add_issue_comment archive_issue upload_to_sharepoint send_teams_chat_message merge_pull_request ].each do |name|
      assert_not @chat.asks_approval_for?(@connection, tool.new("fake_tools_#{name}", name, false)), "#{name} should not ask"
    end
  end

  test "the chat's permissions list the tools allowed for it, and not a deletion approved with them" do
    stub_replies reply_with(tool_calls: [ tool_call(:fake_tools_create_ticket, title: "a", body: "b"), tool_call(:fake_tools_delete_ticket, number: "1042") ]),
      "OK."
    respond(@chat)
    created, deleted = @chat.undecided_tool_calls.order(:id).to_a
    @chat.decide deleted, approved: true, in_chat: true
    @chat.decide created, approved: true, in_chat: true

    assert_equal [ "fake_tools_create_ticket" ], @chat.loosened_tool_names
  end

  test "allowing everything needs the account's consent, and then nothing asks" do
    @chat.update!(permission_mode: "everything")
    assert_equal "edits", @chat.permission_mode
    ask_to @chat, :delete_ticket, number: "1042"
    assert @chat.reload.waiting_for_approval?
    @chat.decide @chat.undecided_tool_calls.sole, approved: false
    perform_enqueued_jobs

    @user.account.update!(allow_everything_enabled: true)
    @chat = Chat.find(@chat.id)
    assert_equal "edits", @chat.permission_mode, "a choice the account didn't allow isn't kept for later"
    @chat.update!(permission_mode: "everything")
    assert_equal "everything", @chat.permission_mode
    assert_equal %w[ ask edits everything ], Chat.permission_modes_in(@user.account)
    @chat.post "Delete it"
    ask_to @chat, :delete_ticket, number: "1045"
    assert_equal [ "1045" ], fake_tools.calls.map { it[:arguments]["number"] }
  end

  test "an agent proposal still asks when everything is allowed" do
    @user.account.update!(allow_everything_enabled: true)
    @chat.reload.update!(permission_mode: "everything")
    assert @chat.allows_everything?

    stub_replies tool_call(:propose_agent, name: "Invoice reminder", instructions: "List the overdue invoices.", trigger: "schedule", frequency: "weekly", day_of_week: 1, time_of_day: "09:00", connection_ids: [ @connection.id ], delivery: "email"),
      "OK."
    respond(@chat)

    assert_equal [ "propose_agent" ], @chat.undecided_tool_calls.map(&:name)
  end

  test "a run fed from outside keeps asking whatever the chat allows" do
    @user.account.update!(allow_everything_enabled: true)
    agents(:daily_summary).update!(connection_ids: [ @connection.id ])
    run = agents(:daily_summary).run_later(trigger: :webhook, input: "Open a new ticket.")
    run.reload.update!(permission_mode: "everything")
    assert run.allows_everything?

    ask_to run, :create_ticket

    assert run.reload.waiting_for_approval?
    assert_empty fake_tools.calls
    assert_not run.allowable_in_chat?(Decision.new(run.undecided_tool_calls.sole, chat: run))
  end

  test "a waiting change knows why it asked: the chat's mode, a deletion, an agent's run, a run fed from outside, or an agent to set up" do
    ask_to @chat, :create_ticket
    assert_equal :ask_first, Decision.new(@chat.undecided_tool_calls.sole, chat: @chat).reason_for_asking

    editing = start_chat.tap { it.update!(permission_mode: "edits") }
    ask_to editing, :delete_ticket, number: "1042"
    assert_equal :sensitive, Decision.new(editing.undecided_tool_calls.sole, chat: editing).reason_for_asking

    agents(:daily_summary).update!(connection_ids: [ @connection.id ])
    run = agents(:daily_summary).run_later(input: "Open a ticket.")
    ask_to run, :create_ticket
    assert_equal :agent_run, Decision.new(run.undecided_tool_calls.sole, chat: run).reason_for_asking

    fed_from_outside = agents(:daily_summary).run_later(trigger: :webhook, input: "Open a new ticket.")
    ask_to fed_from_outside, :create_ticket
    assert_equal :outside_input, Decision.new(fed_from_outside.undecided_tool_calls.sole, chat: fed_from_outside).reason_for_asking

    proposing = start_chat
    stub_replies tool_call(:propose_agent, name: "Invoice reminder", instructions: "List the overdue invoices.", trigger: "schedule", frequency: "weekly", day_of_week: 1, time_of_day: "09:00", connection_ids: [ @connection.id ], delivery: "email"),
      "OK."
    respond(proposing)
    assert_equal :lasting_change, Decision.new(proposing.undecided_tool_calls.sole, chat: proposing).reason_for_asking
  end

  test "a run fed from outside says so first, even once its agent has changed hands, and a change of unknown kind asks as a sensitive one" do
    agents(:daily_summary).update!(connection_ids: [ @connection.id ])
    fed_from_outside = agents(:daily_summary).run_later(trigger: :webhook, input: "Open a new ticket.")
    ask_to fed_from_outside, :create_ticket
    agents(:daily_summary).update_columns(creator_id: users(:mike_acme).id)
    assert_equal :outside_input, Decision.new(fed_from_outside.undecided_tool_calls.sole, chat: Chat.find(fed_from_outside.id)).reason_for_asking

    ask_to @chat, :create_ticket
    Decision::Request.where(tool_call: @chat.undecided_tool_calls.sole).delete_all
    assert_equal :sensitive, Decision.new(@chat.undecided_tool_calls.sole, chat: @chat).reason_for_asking
  end

  test "with changes off for the account, chats and runs are offered only reads" do
    @user.account.update!(changes_disabled: true)

    respond(Chat.find(@chat.id))
    assert_equal %w[ fake_tools_list_tickets fake_tools_search_documents ], connection_tools(@chat).sort
    assert_match "only read", sent_instructions(@chat)

    agents(:daily_summary).update!(connection_ids: [ @connection.id ])
    run = agents(:daily_summary).run_later(input: "Summary").tap { respond(it) }
    assert_equal %w[ fake_tools_list_tickets fake_tools_search_documents ], connection_tools(run).sort
  end

  test "a chat starts allowing edits unless another mode is chosen before the first message" do
    edits = start
    assert edits.allows_edits?
    assert_equal "edits", edits.permission_mode

    assert_equal "ask", start(permission_mode: "ask").permission_mode
  end

  test "a chat the account later stops allowing everything allows edits, and allows everything again once the account does" do
    @user.account.update!(allow_everything_enabled: true)
    Chat.find(@chat.id).update!(permission_mode: "everything")

    @user.account.update!(allow_everything_enabled: false)
    assert_equal "edits", Chat.find(@chat.id).permission_mode

    @user.account.update!(allow_everything_enabled: true)
    assert_equal "everything", Chat.find(@chat.id).permission_mode
  end

  test "a mode that doesn't exist falls back to allowing edits" do
    @chat.update!(permission_mode: "whatever")
    assert_equal "edits", @chat.permission_mode

    assert_equal "edits", start(permission_mode: "").permission_mode
  end

  test "choosing ask first again turns both looser modes off" do
    @user.account.update!(allow_everything_enabled: true)
    chat = start(permission_mode: "everything")
    assert chat.allows_everything?

    chat.update!(permission_mode: "ask")
    assert_not chat.allows_edits?
    assert_not chat.permits_everything?
  end

  private
    def start_chat
      @user.chats.start("Tidy up the tickets", model: ChatModel.default_for(@user), permission_mode: "ask")
    end

    def ask_to(chat, tool, **arguments)
      arguments = { title: "Invoice PDF won't open", body: "Atlas Grocers" } if arguments.empty?
      stub_replies tool_call("fake_tools_#{tool}", **arguments), "OK."
      respond(chat)
    end

    def another_reply_recording_first(chat)
      Object.new.tap do |listener|
        listener.define_singleton_method(:finish) { |*| }
        listener.define_singleton_method(:start) do |_name, _id, payload|
          if !@raced && payload[:sql].start_with?('INSERT INTO "decision_requests"')
            @raced = true
            Decision::Request.insert_all(chat.undecided_tool_calls.map { { tool_call_id: it.id, sensitive: false } })
          end
        end
      end
    end

    def start(**options)
      @user.chats.start("Open ticket", model: ChatModel.default_for(@user), **options)
    end
end
