require "test_helper"

class Chat::TitlingTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @user = users(:amy_acme)
    @chat = @user.chats.start("A customer wants a refund after 20 days. Does our refund policy allow it?", model: ChatModel.default_for(@user))
  end

  test "the first answer queues a title, which the model writes and the page receives" do
    stub_replies "No, 14 days."
    assert_enqueued_with job: Chat::TitleJob, args: [ @chat ] do
      respond(@chat)
    end
    assert_equal "A customer wants a refund after 20 days. Does our refund po…", @chat.reload.title

    stub_replies %("Refund Window Question".)
    streams = nil
    asked = requested_messages { streams = capture_turbo_stream_broadcasts([ @chat, :messages ]) { @chat.generate_title } }.sole

    assert_equal "Refund Window Question", @chat.reload.title
    assert_match "Question: A customer wants a refund after 20 days", asked.last.content
    assert_includes streams.map { it["target"] }, ActionView::RecordIdentifier.dom_id(@chat, :title)
  end

  test "a new title reaches the heading, the window's title and the jump panel's row, for guests too" do
    stub_replies "No, 14 days."
    respond(@chat)
    @chat.update!(project: projects(:budget))
    @chat.show_to_guests

    stub_replies "Refund window question"
    asked = requested_messages do
      @guests = capture_turbo_stream_broadcasts([ @chat, :messages, :guests ]) do
        @streams = capture_turbo_stream_broadcasts([ @chat, :messages ]) { @chat.generate_title }
      end
    end.sole

    [ @streams, @guests ].each do |streams|
      heading = streams.find { it["target"] == ActionView::RecordIdentifier.dom_id(@chat, :title) }
      assert_equal "Refund window question", heading.at_css("template").text.strip
      window = streams.find { it["targets"] == "head title" }
      assert_equal "Refund window question · Acme", window.at_css("template").inner_html
      row = streams.find { it["target"] == ActionView::RecordIdentifier.dom_id(@chat, :jump_panel_title) }
      assert_equal [ "update", "Refund window question" ], [ row["action"], row.at_css("template").inner_html ]
    end
    assert_match "Use sentence case", asked.first.content
  end

  test "the title's cost is charged to the chat" do
    stub_replies "No."
    respond(@chat)
    stub_replies "Refund Window"

    assert_difference -> { @chat.credit_charges.count }, 1 do
      @chat.generate_title
    end
  end

  test "the title is charged to the chat and its creator, while the chat's context still counts its last answer" do
    stub_replies "No."
    respond(@chat)
    stub_replies "Refund Window"

    @chat.generate_title

    title_usage = @chat.account.usages.where(workflow_name: "chat_title").sole
    assert_nil title_usage.chat_id
    assert_equal [ @chat.id, @user.id ], CreditCharge.where(usage: title_usage).pick(:chat_id, :user_id)
    assert_equal @chat.messages.answers.last, @chat.ruby_llm_usages.where(operation: "chat").order(:id).last.message
  end

  test "a renamed chat, a follow-up and a run keep their titles" do
    stub_replies "No."
    respond(@chat)
    @chat.update!(title: "Refund rules")
    @chat.generate_title
    assert_equal "Refund rules", @chat.reload.title

    stub_replies "Going on."
    assert_no_enqueued_jobs only: Chat::TitleJob do
      @chat.post("And exchanges?")
      respond(@chat)
    end

    run = agents(:daily_summary).run_later
    assert_no_enqueued_jobs only: Chat::TitleJob do
      respond(run)
    end
  end

  test "a model failure leaves the first words as the title" do
    stub_replies "No."
    respond(@chat)
    stub_replies RubyLLM::RateLimitError.new("slow down")

    @chat.generate_title

    assert_match "A customer wants a refund", @chat.reload.title
  end
end
