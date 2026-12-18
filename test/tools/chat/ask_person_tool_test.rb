require "test_helper"

class Chat::AskPersonToolTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  QUESTION = {
    question: "Which price should I use?",
    options: [
      { label: "List price ($1,200)", then: "I’ll send the quote at the list price." },
      { label: "Sale price ($990)", then: "I’ll send the quote at the sale price." },
      { label: "Last year’s price ($1,050)", then: "I’ll send the quote at last year’s price." }
    ],
    recommended: 1,
    reason: "The October meeting notes say the sale runs all month."
  }.freeze

  setup do
    @user = users(:amy_acme)
    @connection = connect_fake_tools(@user)
    @chat = @user.chats.start("Prepare a quote for Acme", model: ChatModel.default_for(@user))
  end

  test "chats and agent runs are told to ask rather than guess" do
    respond(@chat)
    run = agents(:daily_summary).run_later.tap { respond(it) }

    [ @chat, run ].each do |chat|
      assert_match "don't guess: ask with options using ask_person", sent_instructions(chat)
    end
  end

  test "an agent's run stops on the question, waits in the queue as a Question, and the model sees the chosen option" do
    agent = agents(:daily_summary)
    agent.update!(connection_ids: [ @connection.id ])
    stub_replies tool_call(:fake_tools_search_documents, query: "price"), tool_call(:ask_person, **QUESTION), "OK."
    run = agent.run_later(trigger: :manual, input: "Prepare the Acme quote").tap { respond(it) }.reload

    assert run.waiting_for_approval?
    decision = Decision::Queue.new(@user).sole
    assert_equal [ :question, "Question", "Which price should I use?" ], [ decision.kind, decision.kind_label, decision.summary ]
    assert_nil decision.target

    assert Chat::Question.new(run.undecided_tool_calls.sole).answer(choice: "2")
    perform_enqueued_jobs

    result = sent_tool_results(run).find { it.include?("chose option") }
    assert_equal "The person chose option 2: Sale price ($990). The next step you wrote for this option: I’ll send the quote at the sale price.", result
    assert run.reload.idle?
    assert_empty Decision::Queue.new(@user).to_a
  end

  test "a run's question counts wherever a decision does, until it is answered" do
    agent = agents(:daily_summary)
    stub_replies tool_call(:ask_person, **QUESTION), "OK."
    run = agent.run_later.tap { respond(it) }.reload
    question = run.undecided_tool_calls.sole

    assert_equal [ question ], @user.pending_decisions.to_a
    assert_equal [ run ], @user.runs_awaiting_approval.to_a
    assert Chat::Wait.new(run, viewer: @user).question?
    assert_equal :expecting, Agent::Face.of_run(run, timeline: Chat::Timeline.of(run), yours: true)
    assert_equal [ [ "Ask a person", :waiting ] ], Chat::Timeline.of(run).decisions.map { [ it.label, it.state ] }

    stub_replies "At the sale price."
    assert Chat::Question.new(question).answer(choice: "2", by: @user)

    assert_empty @user.pending_decisions
    assert_equal [ [ :approved, "Amy Young" ] ], Chat::Timeline.of(run.reload).decisions.map { [ it.state, it.decider ] }
    perform_enqueued_jobs
    assert_equal [ [ :approved, "Amy Young" ] ], Chat::Timeline.of(run.reload).decisions.map { [ it.state, it.decider ] }
  end

  test "a free answer goes back in the person's words" do
    ask
    stub_replies "All right."

    assert Chat::Question.new(@chat.undecided_tool_calls.sole).answer(text: "  Give this customer   $1,000. ")
    perform_enqueued_jobs

    assert_equal "Instead of picking an option, the person wrote: Give this customer $1,000.", tool_results.last
  end

  test "an answer that names no option and says nothing is refused, and the question keeps waiting" do
    ask
    question = Chat::Question.new(@chat.undecided_tool_calls.sole)

    assert_not question.answer(choice: "7")
    assert_not question.answer(text: "   ")
    assert @chat.awaiting_decision_on?(question.tool_call.reload)
  end

  test "an answer from the card says whether it landed, was refused, or came after another" do
    ask
    tool_call = @chat.undecided_tool_calls.sole

    assert_equal :invalid, @chat.answer_on(tool_call, { text: " " }, by: @user)
    assert_equal :answered, @chat.answer_on(tool_call, { choice: "2" }, by: @user)
    assert_equal :already_answered, @chat.answer_on(tool_call, { choice: "1" }, by: @user)
  end

  test "closing it unanswered tells the model not to pick an option itself" do
    ask
    stub_replies "I’ll carry on once you set the price."

    assert @chat.decide(@chat.undecided_tool_calls.sole, approved: false, reason: "I’ll talk to my manager first.")
    perform_enqueued_jobs

    assert_equal "#{Chat::Question::DISMISSED}\n\nThe user declined: I’ll talk to my manager first.", tool_results.last
    tool_call = @chat.messages.order(:id).flat_map(&:ruby_llm_tool_calls).last
    assert Decision.new(tool_call).question_dismissed?
    assert_equal @user, Decision.new(tool_call).decided_by
  end

  test "of two answers at once only the first lands, and a question can't just be approved" do
    ask
    tool_call = @chat.undecided_tool_calls.sole
    late = Chat::Question.new(RubyLLM::ActiveRecord::ToolCall.find(tool_call.id))

    assert_not @chat.decide(tool_call, approved: true)
    assert Chat::Question.new(tool_call).answer(choice: 1)
    assert_not late.answer(choice: 3)
    perform_enqueued_jobs

    assert_equal 1, tool_results.size
    assert_match "chose option 1", tool_results.sole
  end

  test "it waits for the person even when the chat allows everything, and is still offered when changes are off" do
    @user.account.update!(allow_everything_enabled: true, changes_disabled: true)
    @chat.reload.update!(permission_mode: "everything")
    assert @chat.allows_everything?

    ask

    assert @chat.reload.waiting_for_approval?
    assert_equal [ "ask_person" ], @chat.undecided_tool_calls.map(&:name)
    assert_includes offered_tools(@chat), "ask_person"
  end

  test "a question that can't be shown goes back to the model without a card" do
    ask options: [ { label: "Only option", then: "" } ]

    assert @chat.reload.idle?
    assert_match "Couldn’t ask the question: it needs between 2 and 5 options.", tool_results.last
  end

  test "arguments too long for a card or a WhatsApp message, or that can't be read, go back to the model to be fixed" do
    {
      { question: "S" * 301 } => "the question must be 300 characters or fewer",
      { question: { text: "Which?" } } => "the question is empty",
      { options: [ { label: "L" * 121, then: "" }, { label: "B", then: "" } ] } => "option labels must be 120 characters or fewer",
      { options: [ { label: "A", then: "T" * 301 }, { label: "B", then: "" } ] } => "next step must be text of 300 characters or fewer",
      { options: [ { label: { name: "A" }, then: "" }, { label: "B", then: "" } ] } => "every option needs a label",
      { recommended: 3 } => "(0 to 2)",
      { recommended: nil } => "(0 to 2)",
      { reason: "R" * 501 } => "the reason must be text of 500 characters or fewer",
      { answer_by: "tomorrow 16:00" } => "ISO 8601",
      { answer_by: 1_764_000_000 } => "ISO 8601"
    }.each do |overrides, error|
      @chat = @user.chats.start("Prepare a quote for Acme", model: ChatModel.default_for(@user))
      ask(**overrides)

      assert @chat.idle?, overrides.inspect
      assert_match error, tool_results.last
    end
  end

  test "a recommendation given as text and an empty deadline still make a card" do
    ask recommended: "2", answer_by: ""

    assert @chat.waiting_for_approval?
    assert_equal 3, Chat::Question.waiting_in(@chat).recommended.number
  end

  test "what goes out to everyone watching is the card drawn quiet, with whose answer it waits on and nothing to press" do
    shared = capture_turbo_stream_broadcasts([ @chat, :messages ]) { ask }

    card = Nokogiri::HTML5.fragment(shared.reverse.find { it["action"] == "replace" && it["target"] == "messages" }.to_html).at_css(".question")
    assert_equal "Waiting for Amy Young to answer", card.at_css(".approval__status").text
    assert_equal 3, card.css("div.question__option").size
    assert_empty card.css("form, button, textarea")
  end

  test "a run's question reaches the approver who answers it drawn for them, with its answers, and everyone else quiet" do
    mike = users(:mike_acme)
    agent = agents(:daily_summary)
    agent.update_approvers [ mike ]
    stub_replies tool_call(:ask_person, **QUESTION), "OK."
    run = agent.run_later

    shared = capture_turbo_stream_broadcasts([ run, :messages ]) do
      @approver_view = capture_turbo_stream_broadcasts([ run, :messages, mike ]) { respond(run) }
    end

    messages = ->(streams) { streams.reverse.find { it["action"] == "replace" && it["target"] == "messages" } }
    approver_view = Nokogiri::HTML5.fragment(messages.(@approver_view).to_html)
    assert_equal "A question for you", approver_view.at_css(".question:not(.approval--others) .approval__status").text
    assert_equal 3, approver_view.css(".question form[action$='/answer'] button.question__option").size

    everyone = Nokogiri::HTML5.fragment(messages.(shared).to_html)
    assert_equal "Waiting for Mike Davis to answer", everyone.at_css(".question.approval--others .approval__status").text
    assert_empty everyone.css(".question form")
    assert_includes messages.(shared)["data-withheld-from"].split, mike.id.to_s
  end

  test "once one approver answers, the card stops asking anyone at once, not when the run's next answer ends" do
    mike = users(:mike_acme)
    agent = agents(:daily_summary)
    agent.update_approvers [ @user, mike ]
    stub_replies tool_call(:ask_person, **QUESTION), "OK."
    run = agent.run_later
    respond(run)
    question = run.reload.undecided_tool_calls.sole

    shared = capture_turbo_stream_broadcasts([ run, :messages ]) { Chat::Question.new(question).answer(choice: "2", by: @user) }

    card = shared.reverse.find { it["target"] == ActionView::RecordIdentifier.dom_id(question.message) }
    assert card, "the question's message is drawn again as it's answered"
    assert_nil card["data-withheld-from"], "no one has anything left to answer, so the other approver's page takes this copy"
    assert_empty Nokogiri::HTML5.fragment(card.to_html).css(".question")
  end

  test "the model is told which option the person chose and the next step written for it" do
    question = ask(answer_by: 2.hours.from_now.iso8601).undecided_tool_calls.sole
    perform_enqueued_jobs { Chat::Question.new(question).answer(choice: "2", by: @user) }

    assert_match "The person chose option 2: Sale price ($990). The next step you wrote for this option:", tool_results.sole
  end

  test "an answer written in place of the options tells the model it came instead of an option" do
    question = ask.undecided_tool_calls.sole
    perform_enqueued_jobs { Chat::Question.new(question).answer(text: "Use last month’s price", by: @user) }

    assert_equal "Instead of picking an option, the person wrote: Use last month’s price", tool_results.sole
  end

  test "the links the run read go out to no one but the person whose tools read them" do
    shared = capture_turbo_stream_broadcasts([ @chat, :messages ]) { ask tool_call(:fake_tools_search_documents, query: "price") }

    shared.each { assert_not_includes it.to_html, "drive.corp.example" }
  end

  test "the chat says a question is waiting, not an approval: to its creator, to answer it; to anyone else, on whom" do
    shared = personal = nil
    personal = capture_turbo_stream_broadcasts([ @chat, :messages, @user ]) do
      shared = capture_turbo_stream_broadcasts([ @chat, :messages ]) { ask }
    end

    status, announcement = ActionView::RecordIdentifier.dom_id(@chat, :status), ActionView::RecordIdentifier.dom_id(@chat, :announcement)
    assert_includes last_to(personal, status).to_html, "Waiting for your answer."
    assert_includes last_to(personal, announcement).to_html, "A question is waiting for your answer."
    assert_includes last_to(shared, status).to_html, "Waiting for Amy Young to answer before it can go on."
    assert_includes last_to(shared, announcement).to_html, "A question is waiting for Amy Young to answer."
  end

  test "a run's waiting line asks the approver who answers to act, on their own stream, and tells everyone else whose answer it waits on" do
    mike = users(:mike_acme)
    agent = agents(:daily_summary)
    agent.update_approvers [ mike ]
    stub_replies tool_call(:ask_person, **QUESTION), "OK."
    run = agent.run_later

    shared = capture_turbo_stream_broadcasts([ run, :messages ]) do
      @approver_view = capture_turbo_stream_broadcasts([ run, :messages, mike ]) do
        @created = capture_turbo_stream_broadcasts([ run, :messages, @user ]) { respond(run) }
      end
    end

    status, announcement = "status_chat_#{run.id}", "announcement_chat_#{run.id}"
    approver_view = Nokogiri::HTML5.fragment(last_to(@approver_view, status).to_html).at_css(".chat-status__waiting")
    assert_equal "Waiting for your answer.", approver_view.text
    assert_not_includes approver_view.classes, "chat-status__waiting--others"
    assert_equal [ "agent-face--expecting" ], last_to(@approver_view, status).css("svg.agent-face").map { it.classes.second }
    assert_equal "A question is waiting for your answer.", last_to(@approver_view, announcement).at_css("template").inner_html.strip

    everyone = Nokogiri::HTML5.fragment(last_to(shared, status).to_html).at_css(".chat-status__waiting")
    assert_equal "Waiting for Mike Davis to answer before it can go on.", everyone.text
    assert_includes everyone.classes, "chat-status__waiting--others"
    assert_empty last_to(shared, status).css("svg.agent-face")
    assert_equal "A question is waiting for Mike Davis to answer.", last_to(shared, announcement).at_css("template").inner_html.strip
    assert_equal [ mike.id.to_s ], [ status, announcement ].map { last_to(shared, it)["data-withheld-from"] }.uniq
    assert_nil last_to(@created, status), "the run's creator answers nothing, so reads the line everyone does"

    stub_replies "Sending it at the sale price."
    answered = capture_turbo_stream_broadcasts([ run, :messages ]) do
      @answered_approver_view = capture_turbo_stream_broadcasts([ run, :messages, mike ]) do
        Chat::Question.new(run.undecided_tool_calls.sole).answer(choice: "2", by: mike)
      end
    end

    assert_includes last_to(answered, status).to_html, "Writing a reply…"
    assert_nil last_to(answered, status)["data-withheld-from"]
    assert_nil last_to(@answered_approver_view, status)
  end

  private
    def ask(*earlier, **overrides)
      stub_replies(*earlier, tool_call(:ask_person, **QUESTION.merge(overrides)), "OK.")
      respond(@chat)
      @chat.reload
    end

    def tomorrow_at(hour)
      (@tomorrow ||= Date.tomorrow).in_time_zone.change(hour: hour)
    end

    def tool_results
      @chat.messages.where(role: "tool").order(:id).pluck(:content)
    end

    def last_to(streams, target)
      streams.reverse.find { it["target"] == target }
    end
end
