require "test_helper"

class Chat::GuestVisibilityTest < ActiveSupport::TestCase
  RESULT_TEXT = "Revenue rose 18% over the previous quarter"
  SOURCE_URL = "https://drive.corp.example/docs/q3-sales"
  WEB_URL = "https://www.news.example/story"

  setup do
    @amy = users(:amy_acme)
    connect_fake_tools(@amy)
    @chat = @amy.chats.start("How are Q3 sales? #{WEB_URL}", model: ChatModel.default_for(@amy), project: projects(:budget))
    @chat.show_to_guests
  end

  test "a guest watching an answer stream in gets no link either" do
    stub_replies reply_with("[summary](https&#58;//secret.example.com/1) and www.secret.example.com/2")

    streamed = capture_turbo_stream_broadcasts([ @chat, :messages, :guests ]) { respond(@chat) }.find { it["target"].start_with?("content_") }

    assert_includes streamed.to_html, "summary"
    assert_no_match "href", streamed.to_html
    assert_no_match "secret.example", streamed.to_html
  end

  test "guests watching get the guest view of every update, and nothing while the chat isn't shown to them" do
    stub_replies tool_call(:fake_tools_search_documents, query: "Q3 sales"), "Revenue grew 18%: [Q3 Sales Report](#{SOURCE_URL})."

    streams = capture_turbo_stream_broadcasts([ @chat, :messages, :guests ]) { respond(@chat) }

    assert streams.any? { it.to_html.include?("Revenue grew 18%") }
    streams.each do |stream|
      assert_no_match RESULT_TEXT, stream.to_html
      assert_no_match "corp.example", stream.to_html
      assert_no_match "Fake Tools", stream.to_html
    end

    @chat.hide_from_guests
    @chat.post("And Q4?")
    stub_replies "Q4 hasn’t closed yet."
    assert_empty capture_turbo_stream_broadcasts([ @chat, :messages, :guests ]) { respond(@chat) }
  end

  test "guests hear how the answer ended, and no decision it waits on" do
    stub_replies RubyLLM::RateLimitError.new(nil)
    assert_equal [ "" ], guest_announcements { respond(@chat) }

    @chat.post("And Q4?")
    stub_replies "Revenue grew 18%."
    assert_equal "The reply is done.", guest_announcements { respond(@chat) }.last

    @chat.post("Which price should the quote use?")
    stub_replies tool_call(:ask_person, question: "Which price should I use?", options: [ { label: "List", then: "" }, { label: "Sale", then: "" } ], recommended: 0, reason: "The contract says so."), "OK."
    assert_equal [ "Writing a reply…" ], guest_announcements { respond(@chat) }.uniq
    assert @chat.reload.waiting_for_approval?
  end

  test "guests lose an empty reply that is taken away, as members do" do
    reply = @chat.messages.create!(role: "assistant", content: "")

    removed = capture_turbo_stream_broadcasts([ @chat, :messages, :guests ]) { reply.destroy! }

    assert_equal [ [ "remove", ActionView::RecordIdentifier.dom_id(reply) ] ], removed.map { [ it["action"], it["target"] ] }
  end

  private
    def guest_announcements(&)
      capture_turbo_stream_broadcasts([ @chat, :messages, :guests ], &)
        .select { it["target"] == "announcement_chat_#{@chat.id}" }.map { it.at("template").text.strip }
    end
end
