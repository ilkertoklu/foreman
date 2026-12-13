require "test_helper"

class AgentMailerTest < ActionMailer::TestCase
  test "approval needed links to the run inside its account" do
    run = agents(:daily_summary).run_later

    mail = AgentMailer.approval_needed(run)

    assert_equal [ "amy@acme.example" ], mail.to
    assert_equal "Daily support summary is waiting for your approval", mail.subject
    assert_match "/1000001/chats/#{run.id}", mail.text_part.body.to_s
    assert_match "/1000001/chats/#{run.id}", mail.html_part.body.to_s
    assert_no_match "from outside", mail.text_part.body.to_s
  end

  test "a run waiting on a question asks it and links to its card in the queue" do
    run = agents(:daily_summary).run_later
    stub_replies tool_call(:ask_person, question: "Which team?", options: [ { label: "Support", then: "" }, { label: "Sales", then: "" } ], recommended: 0, reason: "The request came from support."),
      "OK."
    respond(run)

    mail = AgentMailer.approval_needed(run.reload)

    assert_equal "Daily support summary has a question for you", mail.subject
    assert_match "Which team?\n1. Support (recommended)\n2. Sales", mail.text_part.body.to_s
    assert_match "/1000001/decisions?selected=#{run.undecided_tool_calls.sole.id}", mail.html_part.body.to_s
    assert_no_match "won’t make any other changes", mail.text_part.body.to_s
  end

  test "an approval asked by a webhook run warns that outside text started it" do
    run = agents(:github_triage).run_later(trigger: :webhook, input: "{}")

    assert_match "A webhook request from outside started this run.", AgentMailer.approval_needed(run).text_part.body.to_s
  end

  test "an approval asked by a watched tool's run says in a whole sentence what started it" do
    run = agents(:github_triage).run_later(trigger: :watch, input: "{}")

    assert_match "A new item in the watched tool started this run. This content", AgentMailer.approval_needed(run).text_part.body.to_s
    assert_match "A new item in the watched tool started this run. This content", AgentMailer.approval_needed(run).html_part.body.to_s
  end

  test "a finished run's answer is mailed as HTML and text to the creator and the extra recipients" do
    travel_to Time.zone.local(2026, 12, 3, 9, 5)
    agent = agents(:daily_summary)
    agent.update!(recipients: "Team@acme.example, manager@acme.example")
    run = agent.run_later
    run.messages.create!(role: "assistant", content: "## Summary\n\nToday **3** tickets were opened.")

    mail = AgentMailer.run_finished(run)

    assert_equal %w[ amy@acme.example team@acme.example manager@acme.example ], mail.to
    assert_equal "Daily support summary: December 3, 09:05", mail.subject
    assert_match "<strong>3</strong>", mail.html_part.body.to_s
    assert_match "Today **3** tickets were opened.", mail.text_part.body.to_s
    assert_match "/1000001/chats/#{run.id}", mail.html_part.body.to_s
  end

  test "a failed run says why" do
    run = agents(:daily_summary).run_later
    run.update!(status: :failed, reply_error: "The model provider is very busy right now.")

    mail = AgentMailer.run_failed(run)

    assert_equal "Daily support summary couldn’t finish its run", mail.subject
    assert_match "very busy", mail.text_part.body.to_s
  end

  test "nothing is sent about a run whose agent was deleted meanwhile" do
    run = agents(:daily_summary).run_later
    agents(:daily_summary).destroy

    assert_no_emails do
      AgentMailer.approval_needed(run.reload).deliver_now
      AgentMailer.run_finished(run).deliver_now
      AgentMailer.run_failed(run).deliver_now
    end
  end
end
