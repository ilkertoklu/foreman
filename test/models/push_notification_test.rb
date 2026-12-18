require "test_helper"

class PushNotificationTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper, PushTestHelper

  setup do
    @user = users(:dana_globex)
    subscribe @user
  end

  test "a push carries the account, the event and where it leads, and no words of the chat" do
    stub_replies tool_call(:fake_tools_create_ticket, title: "Invoice PDF won’t open", body: "Atlas Grocers"), "OK."
    run = perform_enqueued_jobs(only: PushSubscription::DeliveryJob) { agents(:weekly_report).run_later.tap { respond(it) } }

    payload = pushes.sole[:payload]
    assert_equal({ "account" => "Globex", "event" => "decisions", "path" => "/#{@user.account.external_id}/decisions" }, payload)
    assert_no_match(/Invoice|Atlas|fake_tools|ticket/i, payload.to_json)
    assert_equal "waiting_for_approval", run.status
  end

  test "a question the assistant asks is pushed as a decision" do
    chat = @user.chats.start("Draft a proposal", model: ChatModel.default_for(@user))
    stub_replies tool_call(:ask_person, question: "Which price?", options: [ { label: "List", then: "" }, { label: "Promotion", then: "" } ], recommended: 1, reason: "The promotion is still on."),
      "OK."

    perform_enqueued_jobs(only: PushSubscription::DeliveryJob) { respond(chat) }

    assert_equal "decisions", pushes.sole[:payload]["event"]
    assert_includes @user.pending_decisions, chat.undecided_tool_calls.sole
  end

  test "decisions arriving within two minutes of a push are pushed once more when the window ends" do
    travel_to Time.zone.local(2026, 11, 24, 10, 0) do
      stub_replies tool_call(:fake_tools_create_ticket, title: "New", body: "Note"), "OK."
      perform_enqueued_jobs(only: PushSubscription::DeliveryJob) { respond agents(:weekly_report).run_later }
    end

    travel_to Time.zone.local(2026, 11, 24, 10, 0, 30) do
      assert_enqueued_jobs 1, only: PushNotification::DecisionsJob do
        perform_enqueued_jobs(only: PushSubscription::DeliveryJob) do
          [ agents(:weekly_report), agents(:support_tickets) ].each do |agent|
            stub_replies tool_call(:fake_tools_create_ticket, title: "New", body: "Note"), "OK."
            respond agent.run_later
          end
        end
      end
    end
    assert_equal 1, pushes.size

    travel_to Time.zone.local(2026, 11, 24, 10, 2) do
      perform_enqueued_jobs(only: PushNotification::DecisionsJob)
      perform_enqueued_jobs(only: PushSubscription::DeliveryJob)
    end
    assert_equal 2, pushes.size
  end

  test "the push at the window's end is skipped once everything was decided" do
    travel_to Time.zone.local(2026, 11, 24, 10, 0) do
      stub_replies tool_call(:fake_tools_create_ticket, title: "New", body: "Note"), "OK."
      respond agents(:weekly_report).run_later
    end
    travel_to Time.zone.local(2026, 11, 24, 10, 1) do
      stub_replies tool_call(:fake_tools_create_ticket, title: "New", body: "Note"), "OK."
      respond agents(:support_tickets).run_later
    end
    @user.pending_decisions.each { it.message.chat.decide it, approved: false }
    clear_enqueued_jobs

    travel_to(Time.zone.local(2026, 11, 24, 10, 2)) { PushNotification::DecisionsJob.perform_now(@user) }

    assert_no_enqueued_jobs only: PushSubscription::DeliveryJob
  end

  test "a finished chat and a failed run are pushed only to those who chose them" do
    chat = chats(:greeting)
    chat.post "Hi"
    stub_replies "Hi"
    assert_no_enqueued_jobs(only: PushSubscription::DeliveryJob) { respond(chat) }

    @user.update!(push_chat_finished: true)
    stub_replies "Hi again"
    chat.reload.post "Once more"
    assert_enqueued_with(job: PushSubscription::DeliveryJob, args: ->(args) { args.last[:event] == "chat_finished" && args.last[:path].end_with?("/chats/#{chat.id}") }) { respond(chat) }

    run = agents(:weekly_report).run_later
    stub_replies RubyLLM::RateLimitError.new(nil)
    respond(run)
    assert_enqueued_with(job: PushSubscription::DeliveryJob, args: ->(args) { args.last[:event] == "run_failed" })

    @user.update!(push_run_failed: false)
    clear_enqueued_jobs
    PushNotification.answer_ended(run.reload)
    assert_no_enqueued_jobs only: PushSubscription::DeliveryJob
  end

  test "an agent that tells of every run pushes each finished run as an answer, and one that never tells pushes nothing" do
    @user.update!(push_chat_finished: true)
    agent = agents(:weekly_report)

    stub_replies "The summary is ready."
    assert_no_enqueued_jobs(only: PushSubscription::DeliveryJob) { respond(agent.run_later) }

    agent.update!(notify: "every_run")
    stub_replies "The summary is ready."
    run = agent.run_later
    assert_enqueued_with(job: PushSubscription::DeliveryJob, args: ->(args) { args.last[:event] == "chat_finished" && args.last[:path].end_with?("/chats/#{run.id}") }) { respond(run) }

    agent.update!(notify: "never")
    clear_enqueued_jobs
    stub_replies tool_call(:fake_tools_create_ticket, title: "New", body: "Note"), "OK."
    waiting = agent.run_later
    respond(waiting)
    stub_replies RubyLLM::RateLimitError.new(nil)
    respond(agent.run_later)

    assert_equal "waiting_for_approval", waiting.reload.status
    assert_no_enqueued_jobs only: [ PushSubscription::DeliveryJob, PushNotification::DecisionsJob ]
  end

  test "a reader asking a teammate's chat again hears when their own answer is ready" do
    zoe = users(:zoe_globex)
    zoe.update!(push_chat_finished: true)
    zoe_device = subscribe(zoe, endpoint: "https://fcm.googleapis.com/fcm/send/device-2")
    chat = @user.chats.start("How were Q3 sales?", model: ChatModel.default_for(@user), project: projects(:globex_hq))
    stub_replies "Dana's answer."
    respond(chat)
    stub_replies "Zoe's answer."

    fork = chat.reload.fork_for(zoe, from: chat.messages.answers.order(:id).last)
    assert_enqueued_with(job: PushSubscription::DeliveryJob, args: ->(args) { args.first == zoe_device }) { respond(fork) }
  end

  test "nothing is pushed without keys" do
    stub_env "VAPID_PRIVATE_KEY" => nil
    stub_replies tool_call(:fake_tools_create_ticket, title: "New", body: "Note"), "OK."

    assert_not PushNotification.configured?
    assert_no_enqueued_jobs(only: PushSubscription::DeliveryJob) { respond agents(:weekly_report).run_later }
  end
end
