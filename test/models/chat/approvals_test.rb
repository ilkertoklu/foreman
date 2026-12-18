require "test_helper"

class Chat::ApprovalsTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @user = users(:dana_globex)
    @chat = chats(:ticket_request)
  end

  test "every card of a chat asks who decides in it once" do
    run, approver = chats(:support_tickets_run), users(:dana_globex)

    assert_equal [ approver ], run.deciders
    assert_no_queries { [ run.deciders, approver.decides_in?(run) ] }
  end

  test "a change waits for approval and doesn't run" do
    chat = start_asking_first
    stub_replies tool_call(:fake_tools_create_ticket, title: "Invoice PDF won’t open", body: "Atlas Grocers"), "OK."

    respond(chat)

    assert chat.waiting_for_approval?
    assert_empty fake_tools.calls
    assert_equal [ "fake_tools_create_ticket" ], chat.undecided_tool_calls.map(&:name)
  end

  test "a denied change reaches its asker whole, while everyone else's copy keeps what it was asked to do back" do
    @chat.decide @chat.undecided_tool_calls.sole, approved: false, reason: "Let’s talk to the team first."
    stub_replies "OK, I didn’t open it."

    shared = capture_turbo_stream_broadcasts([ @chat, :messages ]) do
      @own = capture_turbo_stream_broadcasts([ @chat, :messages, @user ]) { perform_enqueued_jobs(only: Chat::ResponseJob) }
    end

    page = ->(streams) { Nokogiri::HTML5.fragment(streams.reverse.find { it["action"] == "replace" && it["target"] == "messages" }.to_html) }
    assert_equal "Dana Adams denied · Let’s talk to the team first.", page.(@own).at_css(".approval--signed .approval__outcome").text
    assert_includes page.(@own).at_css(".approval--signed .approval__fields").text, "Atlas Grocers"
    assert_nil page.(@own).at_css(".tool-group"), "the decision shows once, as its card"
    assert_equal "Denied · Fake Tools", page.(@own).at_css(".approval--signed .approval__status").text
    assert page.(shared).at_css(".tool-call--withheld")
    assert_nil page.(shared).at_css(".approval--signed")
    assert_not_includes page.(shared).to_html, "Atlas Grocers"
    assert_equal @user.id.to_s, shared.reverse.find { it["target"] == "messages" }["data-withheld-from"]
  end

  test "an approved card reads as running while the agent picks it up, never as unfinished" do
    streams = capture_turbo_stream_broadcasts([ @chat, :messages, @user ]) do
      @chat.decide @chat.undecided_tool_calls.sole, approved: true, by: @user
    end

    outcomes = streams.filter_map { Nokogiri::HTML5.fragment(it.to_html).at_css(".approval--signed .approval__outcome")&.text }
    assert_equal [ "Dana Adams approved · running…" ], outcomes
  end

  test "the approval card broadcast from the job reaches its decider with working, prefixed buttons" do
    chat = start_asking_first
    stub_replies tool_call(:fake_tools_create_ticket, title: "Invoice PDF won’t open", body: "Atlas Grocers"), "OK."

    streams = capture_turbo_stream_broadcasts([ chat, :messages, @user ]) { respond(chat) }
    tool_call = chat.undecided_tool_calls.sole
    page = streams.reverse.find { it["action"] == "replace" && it["target"] == "messages" }.to_html

    assert_includes page, %(action="/1000002/chats/#{chat.id}/tool_calls/#{tool_call.id}/approval")
    assert_includes page, %(action="/1000002/chats/#{chat.id}/tool_calls/#{tool_call.id}/denial")
    assert_includes page, %(<span class="approval__state">Waiting for your approval</span> · Fake Tools)
    assert_includes page, "Open ticket: Invoice PDF won’t open"
    assert_includes page, %(aria-describedby="#{ActionView::RecordIdentifier.dom_id(tool_call, :title)}")
  end

  test "a run's change reaches the approver it waits on drawn for them, while the run's creator and everyone else read whose it is" do
    approver = users(:zoe_globex)
    agent = agents(:weekly_report)
    agent.update_approvers [ approver ]
    stub_replies tool_call(:fake_tools_create_ticket, title: "Invoice PDF won’t open", body: "Atlas Grocers"), "OK."
    run = agent.run_later

    shared = capture_turbo_stream_broadcasts([ run, :messages ]) do
      @approver_view = capture_turbo_stream_broadcasts([ run, :messages, approver ]) do
        @created = capture_turbo_stream_broadcasts([ run, :messages, @user ]) { respond(run) }
      end
    end

    last_page = ->(streams) { streams.reverse.find { it["action"] == "replace" && it["target"] == "messages" } }
    tool_call = run.undecided_tool_calls.sole
    approver_view = Nokogiri::HTML5.fragment(last_page.(@approver_view).to_html)
    assert_equal "Waiting for your approval · Fake Tools", approver_view.at_css(".approval:not(.approval--others) .approval__status").text
    assert approver_view.at_css("form[action$='/tool_calls/#{tool_call.id}/approval']")

    created = Nokogiri::HTML5.fragment(last_page.(@created).to_html)
    assert_equal "Waiting for Zoe King to approve · Fake Tools", created.at_css(".approval.approval--others .approval__status").text
    assert_empty created.css("form[action$='/approval'], form[action$='/denial']")

    assert_equal [ @user.id, approver.id ].map(&:to_s).sort, last_page.(shared)["data-withheld-from"].split.sort
    assert_nil Nokogiri::HTML5.fragment(last_page.(shared).to_html).at_css(".approval")
  end

  test "the question everyone else reads has no answer buttons, even when the decider's own request draws it" do
    chat = start_asking_first
    stub_replies tool_call(:ask_person, question: "Which customer is this for?", options: [ { label: "Atlas Grocers", then: "I’ll open it for Atlas Grocers." }, { label: "Metro Yards", then: "I’ll open it for Metro Yards." } ], recommended: 1), "OK."

    shared = Current.set(user: @user) { capture_turbo_stream_broadcasts([ chat, :messages ]) { respond(chat) } }

    card = Nokogiri::HTML5.fragment(shared.reverse.find { it["action"] == "replace" && it["target"] == "messages" }.to_html)
    assert card.at_css(".approval.approval--others")
    assert_empty card.css("form[action*='/tool_calls/']")
  end

  test "approving runs the tool and the answer continues" do
    tool_call = @chat.undecided_tool_calls.sole
    stub_replies "Ticket #1048 opened."
    assert_not Decision.new(tool_call).signed?

    assert_enqueued_with job: Chat::ResponseJob do
      @chat.decide tool_call, approved: true
    end
    perform_enqueued_jobs

    assert Decision.new(tool_call.reload).signed?

    assert_equal [ "create_ticket" ], fake_tools.calls.map { it[:name] }
    assert @chat.reload.idle?
    assert_equal "Ticket #1048 opened.", @chat.messages.order(:id).last.content
  end

  test "an approved change's result tells the model who approved it, so its report doesn't say it ran unasked" do
    tool_call = @chat.undecided_tool_calls.sole
    stub_replies "Ticket #1048 opened."

    @chat.decide tool_call, approved: true, by: @user
    perform_enqueued_jobs

    result = tool_messages(@chat).sole
    assert_equal tool_call.tool_call_id, result.tool_call_id
    assert_match "#{@user.name} approved this action, and the tool ran after approval.", result.content
  end

  test "a read that needed no approval gets no note" do
    chat = start_asking_first
    stub_replies tool_call(:fake_tools_search_documents, query: "invoice"), "Found it."
    respond(chat)

    assert_no_match "approved", tool_messages(chat).sole.content
  end

  test "two simultaneous decisions start one answer" do
    tool_call = ruby_llm_tool_calls(:ticket_request)
    first, second = Chat.find(@chat.id), Chat.find(@chat.id)

    assert_enqueued_jobs 1, only: Chat::ResponseJob do
      first.decide tool_call, approved: true
      second.decide tool_call, approved: true
    end
  end

  test "a draft approved as the person edited it is sent with their text, and only its text changes" do
    ask_to_send_message
    tool_call = @chat.undecided_tool_calls.sole
    stub_replies "Sent."

    @chat.decide tool_call, approved: true, by: @user, draft: "Hi Mark,\r\nthe decisions are attached. Amy"
    perform_enqueued_jobs

    sent = { "to" => "mark@example.com", "subject" => "Decisions", "body" => "Hi Mark,\nthe decisions are attached. Amy" }
    assert_equal [ sent ], fake_tools.calls.map { it[:arguments] }
    assert_equal sent, Decision.new(tool_call.reload).edited_arguments, "the card reads what was sent"
    assert_includes tool_call.result.content, "The tool ran after approval with this text:\nHi Mark,\nthe decisions are attached. Amy", "the model reads what was sent"
    assert_equal "Hi Mark, the decisions are attached.", tool_call.arguments["body"], "RubyLLM's record of the call stays as the model wrote it"
    assert Decision.new(tool_call).signed?
  end

  test "a draft approved untouched, emptied, or as something other than text is sent as the agent wrote it" do
    [ nil, "", "  ", { "to" => "eve@example.com" }, [ "x" ] ].each do |draft|
      ask_to_send_message
      tool_call = @chat.undecided_tool_calls.sole

      assert @chat.decide(tool_call, approved: true, by: @user, draft: draft)
      assert_equal "Hi Mark, the decisions are attached.", Decision.new(tool_call.reload).edited_arguments["body"], draft.inspect
      assert_equal "mark@example.com", Decision.new(tool_call).edited_arguments["to"]
    end
  end

  test "text sent with the approval of something other than a draft changes nothing" do
    tool_call = @chat.undecided_tool_calls.sole

    @chat.decide tool_call, approved: true, by: @user, draft: "Some other text"

    assert_equal({ "title" => "Invoice PDF won’t open", "body" => "Atlas Grocers" }, Decision.new(tool_call.reload).edited_arguments)
  end

  test "an edited draft landing after a denial changes nothing" do
    ask_to_send_message
    tool_call = @chat.undecided_tool_calls.sole
    @chat.decide tool_call, approved: false, by: @user

    assert_not Chat.find(@chat.id).decide(tool_call, approved: true, by: @user, draft: "Some other text")
    assert_equal "Hi Mark, the decisions are attached.", Decision.new(tool_call.reload).edited_arguments["body"]
  end

  test "denying skips the tool and tells the model" do
    stub_replies "OK, I didn’t open a ticket."

    @chat.decide @chat.undecided_tool_calls.sole, approved: false
    perform_enqueued_jobs

    assert_empty fake_tools.calls
    assert_equal "OK, I didn’t open a ticket.", @chat.messages.order(:id).last.content
  end

  test "denying with a reason tells the model why" do
    tool_call = @chat.undecided_tool_calls.sole
    stub_replies "Got it. Should I take out the customer’s name and write it again?"

    @chat.decide tool_call, approved: false, reason: "  Keep the customer’s name\n out of the ticket.  "
    perform_enqueued_jobs

    assert_empty fake_tools.calls
    assert_equal "Keep the customer’s name out of the ticket.", Decision.new(tool_call.reload).denial_reason
    result = tool_messages(@chat).sole
    assert_equal tool_call.tool_call_id, result.tool_call_id
    assert_equal({ error: "The person denied this: Keep the customer’s name out of the ticket." }.to_json, result.content)
    assert @chat.reload.idle?
  end

  test "a decision writes no result: RubyLLM gives the model its refusal, with the reason as its note, when the answer goes on" do
    tool_call = @chat.undecided_tool_calls.sole

    @chat.decide tool_call, approved: false, reason: "No need"

    assert_empty @chat.messages.where(role: "tool")
    assert_equal "denied", tool_call.reload.approval
    assert_equal({ "note" => "The person denied this: No need" }, tool_call.mcp_result)
  end

  test "a call that has started running can't be denied, and who would have decided isn't kept" do
    tool_call = @chat.undecided_tool_calls.sole
    tool_call.update_columns claimed_until: 1.minute.from_now

    assert_not @chat.decide(tool_call, approved: false, reason: "Never mind")
    assert_equal "pending", tool_call.reload.approval
    assert_nil Decision.new(tool_call).decided_by_id
    assert_nil Decision.new(tool_call).denial_reason
  end

  test "a blank reason denies as before" do
    tool_call = @chat.undecided_tool_calls.sole
    stub_replies "OK."

    @chat.decide tool_call, approved: false, reason: " "
    perform_enqueued_jobs

    assert_nil Decision.new(tool_call.reload).denial_reason
    assert_match "denied", tool_messages(@chat).sole.content.to_s
  end

  test "a reason is cut to its limit" do
    tool_call = @chat.undecided_tool_calls.sole

    @chat.decide tool_call, approved: false, reason: "a" * 600

    assert_equal 500, Decision.new(tool_call.reload).denial_reason.length
  end

  test "of two reasoned denials at once, only the first answers the call" do
    tool_call = @chat.undecided_tool_calls.sole
    same_call_in_another_tab = RubyLLM::ActiveRecord::ToolCall.find(tool_call.id)
    stub_replies "OK."

    @chat.decide tool_call, approved: false, reason: "Me first"
    Chat.find(@chat.id).decide same_call_in_another_tab, approved: false, reason: "Me second"
    perform_enqueued_jobs

    assert_equal "Me first", Decision.new(tool_call.reload).denial_reason
    assert_equal [ { error: "The person denied this: Me first" }.to_json ], tool_messages(@chat).map(&:content)
  end

  test "an approval landing just after a reasoned denial changes nothing" do
    tool_call = @chat.undecided_tool_calls.sole
    same_call_in_another_tab = RubyLLM::ActiveRecord::ToolCall.find(tool_call.id)
    stub_replies "OK."

    assert @chat.decide(tool_call, approved: false, reason: "No need")
    assert_not Chat.find(@chat.id).decide(same_call_in_another_tab, approved: true)
    perform_enqueued_jobs

    assert_equal "denied", tool_call.reload.approval
    assert_empty fake_tools.calls
    assert_equal [ { error: "The person denied this: No need" }.to_json ], tool_messages(@chat).map(&:content)
  end

  test "a denial landing just after an approval changes nothing" do
    tool_call = @chat.undecided_tool_calls.sole
    same_call_in_another_tab = RubyLLM::ActiveRecord::ToolCall.find(tool_call.id)
    stub_replies "Ticket opened."

    assert @chat.decide(tool_call, approved: true)
    assert_not Chat.find(@chat.id).decide(same_call_in_another_tab, approved: false, reason: "Never mind")
    perform_enqueued_jobs

    assert_equal "approved", tool_call.reload.approval
    assert_nil Decision.new(tool_call).denial_reason
    assert_equal [ "create_ticket" ], fake_tools.calls.map { it[:name] }
  end

  test "one call denied with a reason waits for the other's decision" do
    @chat = start_asking_first
    stub_replies reply_with(tool_calls: [ tool_call(:fake_tools_create_ticket, title: "a", body: "b"), tool_call(:fake_tools_delete_ticket, number: "1042") ]),
      "OK."
    respond(@chat)
    create, delete = @chat.undecided_tool_calls.order(:id).to_a

    assert_no_enqueued_jobs only: Chat::ResponseJob do
      @chat.decide delete, approved: false, reason: "Keep this ticket open."
    end
    assert @chat.reload.waiting_for_approval?

    stub_replies "Ticket opened, and 1042 is still there."
    @chat.decide create, approved: true
    perform_enqueued_jobs

    assert_equal [ "create_ticket" ], fake_tools.calls.map { it[:name] }
    assert_equal 2, tool_messages(@chat).size
    assert @chat.reload.idle?
  end

  test "an approval allows that one call: the same change asks again, here and in the next chat" do
    @chat = start_asking_first
    stub_replies tool_call(:fake_tools_delete_ticket, number: "1042"), "OK."
    respond(@chat)
    stub_replies "Deleted."
    @chat.decide @chat.undecided_tool_calls.sole, approved: true
    perform_enqueued_jobs

    @chat = Chat.find(@chat.id)
    @chat.post "Delete one more"
    stub_replies tool_call(:fake_tools_delete_ticket, number: "1045"), "OK."
    respond(@chat)
    assert @chat.reload.waiting_for_approval?

    other = start_asking_first
    stub_replies tool_call(:fake_tools_create_ticket, title: "x", body: "y"), "OK."
    respond(other)
    assert other.reload.waiting_for_approval?
    assert_equal %w[ 1042 ], fake_tools.calls.map { it[:arguments]["number"] }
  end

  test "every built-in tool has a label" do
    chat = users(:mike_acme).chats.start("Hello", model: ChatModel.default_for(users(:mike_acme))).tap { respond(it) }

    assert_empty offered_tools(chat) - Chat::BuiltInTool.names
    assert_equal "Run code", chat.tool_label("run_code")
    assert_equal "Delete record", chat.tool_label("delete_record")
  end

  private
    def start_asking_first
      @user.chats.start("Open a ticket for the invoice problem", model: ChatModel.default_for(@user), permission_mode: "ask")
    end

    def ask_to_send_message
      @chat = @user.chats.start("Write the decisions to Mark", model: ChatModel.default_for(@user), permission_mode: "ask")
      fake_tools.tool("send_message", "Sends an email.", { to: :string, subject: :string, body: :string }, title: "Send email") { "Sent." }
      stub_replies tool_call(:fake_tools_send_message, to: "mark@example.com", subject: "Decisions", body: "Hi Mark, the decisions are attached."), "OK."
      respond(@chat)
    end

    def tool_messages(chat)
      llm(chat).messages.select { it.role == :tool }
    end
end
