require "test_helper"

class Chat::ToolActivity::TurnsTest < ActiveSupport::TestCase
  PRIVATE_FIGURE = "Atlas Grocers 418,250"
  CODE = "print('Atlas Grocers 418,250')"

  setup do
    @amy, @mike = users(:amy_acme), users(:mike_acme)
    connect_fake_tools(@amy)
    @chat = @amy.chats.start("Chart the Q3 sales", model: ChatModel.default_for(@amy), project: projects(:budget))
    @chat.show_to_guests
  end

  test "what goes out live keeps the code back from everyone but the asker" do
    script_code_answer

    shared = personal = guests = nil
    guests = capture_turbo_stream_broadcasts([ @chat, :messages, :guests ]) do
      personal = capture_turbo_stream_broadcasts([ @chat, :messages, @amy ]) do
        shared = capture_turbo_stream_broadcasts([ @chat, :messages ]) { respond(@chat) }
      end
    end

    assert @chat.reload.idle?, @chat.reply_error
    (shared + guests).each do |stream|
      assert_no_match "Atlas Grocers", stream.inner_html
      assert_no_match "418", stream.inner_html
    end
    assert shared.any? { it["data-withheld-from"] == @amy.id.to_s && it.to_html.include?("only Amy Young sees the result") }
    assert shared.any? { it.to_html.include?("chart.png") }
    assert guests.none? { it.to_html.include?("chart.png") }
    assert personal.any? { it.to_html.include?(PRIVATE_FIGURE) }
    assert personal.any? { it.to_html.include?("Atlas Grocers") }
  end

  test "a link the code printed goes out to no one but the asker, even when the code was all the turn ran" do
    stub_replies run_code("print('https://drive.corp.example/atlas-contract')"), "Worked it out."

    shared = personal = nil
    personal = capture_turbo_stream_broadcasts([ @chat, :messages, @amy ]) do
      shared = capture_turbo_stream_broadcasts([ @chat, :messages ]) { respond(@chat) }
    end

    assert shared.none? { it.to_html.include?("drive.corp.example") }
    assert personal.any? { it.to_html.include?("drive.corp.example") }
  end

  test "a link the code printed and the answer repeats is the asker's, even when the code was all the turn ran" do
    stub_replies run_code("print('https://drive.corp.example/atlas-contract')"), "Here’s the contract: https://drive.corp.example/atlas-contract"

    shared = personal = nil
    personal = capture_turbo_stream_broadcasts([ @chat, :messages, @amy ]) do
      shared = capture_turbo_stream_broadcasts([ @chat, :messages ]) { stub_const(Chat::Responding, :STREAM_INTERVAL, 0.seconds) { respond(@chat) } }
    end

    assert shared.reject { it["data-withheld-from"] == @amy.id.to_s }.none? { it.to_html.include?("drive.corp.example") }
    assert personal.any? { it.to_html.include?("drive.corp.example") }
  end

  test "a teammate asking again runs code of their own in their chat, which the first asker doesn't see, and the model never gets hers" do
    answer_with_code
    stub_replies run_code("import os\nprint('Mike total', 77, sorted(os.listdir('attachments')))"), "Mike's answer."

    fork = @chat.fork_for(@mike, from: @chat.messages.answers.order(:id).last)
    respond(fork)

    assert fork.idle?, fork.reply_error
    assert_no_match "Atlas Grocers", sent_messages(fork)
    assert_equal "Mike total 77 []\n", code_report["stdout"], "Amy's chart came back with her code's result, which isn't Mike's"
  end

  private
    def answer_with_code
      script_code_answer
      respond(@chat)
      assert @chat.reload.idle?, @chat.reply_error
    end

    def script_code_answer
      stub_replies tool_call(:fake_tools_search_documents, query: "Q3 sales"), run_code("#{CODE}\n#{CHART}"), "The chart is ready."
    end
end
