require "test_helper"

class Message::DisclosureTest < ActiveSupport::TestCase
  setup do
    @amy, @mike = users(:amy_acme), users(:mike_acme)
    @drive = connect_fake_tools(@amy)
  end

  test "what everyone watching gets, streamed in or whole, has none of them, while the asker's own stream does" do
    chat = @amy.chats.start("How are Q3 sales?", model: ChatModel.default_for(@amy), project: projects(:budget))
    script_answer reply_with(DISGUISED_LINKS)

    shared = nil
    personal = capture_turbo_stream_broadcasts([ chat, :messages, @amy ]) do
      shared = capture_turbo_stream_broadcasts([ chat, :messages ]) { respond(chat) }
    end
    streamed = shared.find { it["target"].start_with?("content_") }
    streamed_to_asker = personal.select { it["target"].end_with?("_stream") }.map { it.at("template").inner_html }.join

    assert_includes streamed.to_html, "escape"
    assert_equal @amy.id.to_s, streamed["data-withheld-from"]
    shared.each { assert_no_match PRIVATE_HOST, it.to_html }
    assert_includes streamed_to_asker, PRIVATE_HOST
    assert_includes personal.last.to_html, %(href="https://#{PRIVATE_HOST}/2")
  end

  test "a teammate's search keeps them back too" do
    ask_in_project DISGUISED_LINKS

    assert_empty Chat.search("corp", by: @mike)
    assert_no_match PRIVATE_HOST, Chat.search("revenue rose", by: @mike).find { it.message&.assistant? }.text
  end

  private
    def ask_in_project(answer)
      chat = @amy.chats.start("How are Q3 sales?", model: ChatModel.default_for(@amy), project: projects(:budget))
      script_answer answer
      chat.tap { respond(it) }
    end

    def script_answer(answer)
      stub_replies tool_call(:fake_tools_search_documents, query: "Q3 sales"), answer
    end
end
