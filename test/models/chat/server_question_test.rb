require "test_helper"

class Chat::ServerQuestionTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper, ActionMailer::TestHelper, PushTestHelper

  INVOICE = {
    mode: "form", message: "Which invoice should I open?",
    requestedSchema: {
      type: "object", required: %w[ number ],
      properties: {
        number: { type: "integer", title: "Invoice number", description: "The number at the top of the invoice." },
        note: { type: "string", title: "Note" },
        urgent: { type: "boolean", title: "Urgent" },
        currency: { type: "string", title: "Currency", oneOf: [ { const: "usd", title: "US dollar" }, { const: "eur", title: "Euro" } ] },
        labels: { type: "array", title: "Labels", items: { type: "string", enum: %w[ refund invoice ] } }
      }
    }
  }.freeze

  setup do
    @amy = users(:amy_acme)
    fake_tools.asking("open_invoice", "Opens an invoice.", { "invoice" => INVOICE }, title: "Open invoice") do
      "Invoice opened: #{fake_tools.responses.to_json}"
    end
    fake_tools.asking("send_invoice", "Sends the invoice to the customer.", { "copy" => {
      mode: "form", message: "Who should get a copy?", requestedSchema: { type: "object", properties: { to: { type: "string", enum: %w[ accounting sales ] } }, required: %w[ to ] }
    } }, title: "Send invoice", read_only: false, destructive: false) { "Sent: #{fake_tools.responses.to_json}" }
    fake_tools.asking("connect_bank", "Connects the bank.", { "login" => { mode: "url", message: "Sign in at the bank", url: "https://bank.sample.example/login?request=7" } },
      title: "Connect bank") { "Connected: #{fake_tools.responses.to_json}" }
    @connection = connect_fake_tools(@amy)
    @chat = @amy.chats.start("Open the invoice", model: ChatModel.default_for(@amy), permission_mode: "ask")
  end

  test "a server's question waits as a decision wherever one counts" do
    subscribe @amy
    perform_enqueued_jobs(only: PushSubscription::DeliveryJob) { ask }
    tool_call = @chat.undecided_tool_calls.sole

    assert @chat.waiting_for_approval?
    assert Decision.new(tool_call).server_question_waiting?
    assert_equal [ tool_call ], @amy.pending_decisions.to_a
    assert_equal "decisions", pushes.sole[:payload]["event"]
    decision = Decision::Queue.new(@amy).sole
    assert_equal [ :question, "Question", "Which invoice should I open?", nil ], [ decision.kind, decision.kind_label, decision.summary, decision.target ]
    wait = Chat::Wait.new(@chat, viewer: @amy)
    assert wait.yours?
    assert_not wait.question?
  end

  test "an agent's run waits on the question: its face expects, its card waits, its approvers are emailed" do
    agent = agents(:daily_summary)
    agent.update!(connection_ids: [ @connection.id ])
    stub_replies tool_call(:fake_tools_open_invoice), "OK."

    run = nil
    assert_enqueued_email_with(AgentMailer, :approval_needed, args: ->(args) { args.first.agent == agent }) do
      run = agent.run_later.tap { respond(it) }.reload
    end

    assert run.waiting_for_approval?
    assert_equal [ run ], @amy.runs_awaiting_approval.to_a
    timeline = Chat::Timeline.of(run)
    assert_equal [ [ "Fake Tools · Open invoice", :waiting ] ], timeline.decisions.map { [ it.label, it.state ] }
    assert_equal :expecting, Agent::Face.of_run(run, timeline: timeline, yours: true)

    stub_replies "Opened."
    assert Chat::ServerQuestion.new(run.undecided_tool_calls.sole).answer({ number: "42" }, question_id: nil, by: @amy)
    perform_enqueued_jobs

    assert run.reload.idle?
    assert_equal [ [ :approved, "Amy Young" ] ], Chat::Timeline.of(run).decisions.map { [ it.state, it.decider ] }
  end

  test "an answer goes to the server typed as it asked, and the call goes on" do
    ask
    question = Chat::ServerQuestion.new(@chat.undecided_tool_calls.sole)
    stub_replies "Invoice opened."

    assert_equal [ "Which invoice should I open?", false ], [ question.text, question.url? ]
    assert question.answer({ number: "42", note: "", urgent: "true", currency: "eur", labels: [ "", "refund" ] }, question_id: question_id, by: @amy)
    tool_call = question.tool_call.reload
    assert_equal @amy.id, Decision.new(tool_call).decided_by_id
    assert_empty @amy.pending_decisions
    perform_enqueued_jobs

    assert_equal({ "action" => "accept", "content" => { "number" => 42, "urgent" => true, "currency" => "eur", "labels" => [ "refund" ] } }, fake_tools.responses["invoice"])
    assert @chat.reload.idle?
    assert Decision.new(tool_call.reload).server_question_answered?
    assert_equal "Fake Tools · Open invoice", @chat.tool_label(tool_call.name)
  end

  test "an answer the question can't take is refused and the question still waits" do
    ask
    question = Chat::ServerQuestion.new(@chat.undecided_tool_calls.sole)

    assert_not question.answer({ number: "forty" }, question_id: question_id, by: @amy)
    assert_nil Decision.new(question.tool_call.reload).decided_by_id
    assert @chat.awaiting_answer_on?(question.tool_call, question_id: question_id)
  end

  test "the first answer wins" do
    ask
    asked = question_id
    first, late = 2.times.map { Chat::ServerQuestion.new(RubyLLM::ActiveRecord::ToolCall.find(@chat.undecided_tool_calls.sole.id), chat: Chat.find(@chat.id)) }

    assert first.answer({ number: "1" }, question_id: asked, by: @amy)
    assert_not late.answer({ number: "2" }, question_id: asked, by: @amy)
    perform_enqueued_jobs

    assert_equal 1, fake_tools.responses.dig("invoice", "content", "number")
  end

  test "declining with a reason keeps the reason from the server" do
    ask
    tool_call = @chat.undecided_tool_calls.sole
    stub_replies "OK, I didn’t open it."

    assert @chat.decide(tool_call, approved: false, reason: "This invoice was canceled.", by: @amy, question_id: question_id)
    perform_enqueued_jobs

    assert_equal({ "action" => "decline" }, fake_tools.responses["invoice"])
    tool_call.reload
    assert Decision.new(tool_call).server_question_declined?
    assert_equal "This invoice was canceled.", Decision.new(tool_call).server_question_reason
  end

  test "declined without a reason it is still closed once the call is done, and can't be approved after" do
    ask
    tool_call = @chat.undecided_tool_calls.sole
    stub_replies "OK."

    assert @chat.decide(tool_call, approved: false, by: @amy)
    perform_enqueued_jobs

    assert_equal({ "action" => "decline" }, fake_tools.responses["invoice"])
    tool_call.reload
    assert Decision.new(tool_call).server_question_declined?
    assert_nil Decision.new(tool_call).server_question_reason
    assert_not @chat.decide(tool_call, approved: true, by: @amy)
  end

  test "a change approved first may still ask; its question is answered by whoever decides, after the approval" do
    stub_replies tool_call(:fake_tools_send_invoice), "OK."
    respond(@chat)
    tool_call = @chat.undecided_tool_calls.sole
    assert_equal "pending", tool_call.approval

    assert @chat.decide(tool_call, approved: true, by: @amy)
    perform_enqueued_jobs
    assert Decision.new(tool_call.reload).server_question_waiting?
    assert_equal [ tool_call ], @amy.pending_decisions.to_a

    question = Chat::ServerQuestion.new(tool_call)
    assert_equal({ "accounting" => "accounting", "sales" => "sales" }, question.choices)
    stub_replies "Sent."
    assert question.answer({ to: "sales" }, question_id: question_id, by: @amy)
    perform_enqueued_jobs

    assert_equal({ "action" => "accept", "content" => { "to" => "sales" } }, fake_tools.responses["copy"])
    assert @chat.reload.idle?
    assert_equal [ "approved", @amy.id ], [ tool_call.reload.approval, Decision.new(tool_call).decided_by_id ]
  end

  test "a page to open is answered by saying it was opened" do
    stub_replies tool_call(:fake_tools_connect_bank), "OK."
    respond(@chat)
    question = Chat::ServerQuestion.new(@chat.undecided_tool_calls.sole)
    assert question.url?
    assert_equal "https://bank.sample.example/login?request=7", question.url

    stub_replies "Connected."
    assert question.answer(nil, question_id: question_id, by: @amy)
    perform_enqueued_jobs

    assert_equal({ "action" => "accept" }, fake_tools.responses["login"])
  end

  private
    def ask
      stub_replies tool_call(:fake_tools_open_invoice), "OK."
      respond(@chat)
    end

    def question_id
      @chat.pending_questions.reject(&:approval?).sole.id
    end
end
