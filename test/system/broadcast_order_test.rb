require "application_system_test_case"

class BroadcastOrderTest < ApplicationSystemTestCase
  setup do
    within_account accounts(:acme)
    @amy = users(:amy_acme)
    @chat = @amy.chats.start("Summarize the quotes", model: ChatModel.default_for(@amy))
    sign_in_as identities(:amy)

    visit chat_path(@chat)
    assert_selector ".message--user", text: "Summarize the quotes"
    page.execute_script("document.querySelectorAll('turbo-cable-stream-source').forEach(source => source.remove())")
    assert_no_selector "turbo-cable-stream-source", visible: :all

    stub_replies "3 quotes are open.", "The biggest is Atlas Grocers’."
    while_answering { @chat.queue "Which one is the biggest?", sender: @amy }
    shared = nil
    personal = capture_turbo_stream_broadcasts([ @chat, :messages, @amy ]) do
      shared = capture_turbo_stream_broadcasts([ @chat, :messages ]) { respond(@chat) }
    end
    @broadcasts = shared + personal
  end

  test "broadcasts that arrive after newer ones leave the newer state on the page" do
    deliver @broadcasts.sort_by { -it["data-sent-at"].to_i }

    assert_selector ".message--assistant", text: "3 quotes are open."
    assert_selector ".message--assistant", text: "The biggest is Atlas Grocers’."
    assert_equal [ "Summarize the quotes", "Which one is the biggest?" ], all(".message--user .message__text", count: 2).map(&:text)
    assert_no_selector ".message--queued"
    assert_text "The reply is done."
  end

  test "messages appended out of order still line up in the order they were sent" do
    appends = @broadcasts.select { it["action"] == "append" && it["target"] == "messages" }.sort_by { it["data-sent-at"].to_i }
    deliver appends.reverse

    assert_equal [ dom_id(@chat.messages.first), *appends.map { message_id(it) } ], all("#messages > .message", count: 4).map { it[:id] }
  end

  test "a late message still lines up after one appended before it, even when that one was redrawn since" do
    first, second = @broadcasts.select { it["action"] == "append" && it["target"] == "messages" }.sort_by { it["data-sent-at"].to_i }
    redrawn = first.dup
    redrawn["action"], redrawn["target"], redrawn["data-sent-at"] = "replace", message_id(first), second["data-sent-at"].to_i + 1
    deliver [ first, redrawn, second ]

    assert_equal [ dom_id(@chat.messages.first), message_id(first), message_id(second) ], all("#messages > .message", count: 3).map { it[:id] }
  end

  test "a catch-up read before a message was redrawn leaves the redrawn message in place" do
    deliver @broadcasts.sort_by { it["data-sent-at"].to_i }
    catch_up = Nokogiri::HTML5.fragment(@chat.current_state_for(@amy)).at("turbo-stream[target=messages]")
    answer = all(".message--assistant").last[:id]
    redrawn = %(<turbo-stream action="update" target="#{answer}" data-sent-at="#{catch_up["data-sent-at"].to_i + 1}"><template>Corrected reply</template></turbo-stream>)

    deliver [ redrawn, catch_up ]

    assert_selector "##{answer}", text: "Corrected reply"
    assert_selector ".message--assistant", text: "3 quotes are open."
  end

  test "an answer reads in order as its words arrive, however they arrive, and the saved answer takes its place" do
    answer = @chat.messages.answers.first
    placeholder = @broadcasts.find { it["target"] == "messages" && it.to_html.include?(%(id="#{dom_id(answer)}")) }
    words = @broadcasts.select { it["target"] == "#{dom_id(answer)}_stream" }
    assert_operator words.size, :>, 1

    deliver [ *words.reverse, placeholder ]
    assert_selector "##{dom_id(answer)}[data-streaming] ##{dom_id(answer, :content)}", text: "3 quotes are open."

    deliver @broadcasts.reject { words.include?(it) }.sort_by { it["data-sent-at"].to_i }
    assert_no_selector "[data-streaming]"
    assert_selector "##{dom_id(answer, :content)}", text: "3 quotes are open."
  end

  private
    def message_id(append)
      append.to_html[/<template>\s*<div id="(message_\d+)"/, 1]
    end
end
