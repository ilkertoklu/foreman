require "test_helper"

class Message::FeedbackTest < ActiveSupport::TestCase
  setup do
    @mike = users(:mike_acme)
    @chat = @mike.chats.start("Hello", model: ChatModel.default_for(@mike))
    respond(@chat)
    @answer = @chat.messages.where(role: "assistant").last
  end

  test "one rating per person on an answer" do
    @answer.feedbacks.create!(user: @mike, rating: :down)

    assert_raises(ActiveRecord::RecordNotUnique) { @answer.feedbacks.create!(user: @mike, rating: :up) }
  end

  test "a rating sent twice at once is one rating, the last one sent" do
    rated_from_another_page = -> { Message.find(@answer.id).feedbacks.create!(user: @mike, rating: :up) }

    racing(rated_from_another_page) { @answer.rate "down", by: @mike }

    assert @answer.feedbacks.reload.sole.down?
  end

  test "each reader sees their own rating, and no one is anyone else's" do
    @answer.feedbacks.create!(user: @mike, rating: :up)

    assert @answer.feedback_from(@mike).up?
    assert_nil @answer.feedback_from(users(:amy_acme))
    assert_nil @answer.feedback_from(nil)
  end

  test "a broadcast answer carries no reader's rating and keeps each reader's own on their page" do
    amy = users(:amy_acme)
    @chat.update!(project: projects(:budget))
    @answer.feedbacks.create!(user: @mike, rating: :up)
    @answer.feedbacks.create!(user: amy, rating: :down)

    streams = capture_turbo_stream_broadcasts([ @chat, :messages ]) { Current.set(user: amy) { @chat.broadcast_turn } }
    feedback = Nokogiri::HTML5.fragment(streams.find { it["target"] == dom_id(@answer) }.to_html).at_css("##{dom_id(@answer, :feedback)}")

    assert feedback.key?("data-turbo-permanent")
    assert_equal %w[ false false ], feedback.css("button").map { it["aria-pressed"] }
  end

  test "feedback goes with its message" do
    @answer.feedbacks.create!(user: @mike, rating: :up)

    @chat.destroy
    assert_empty Message::Feedback.all
  end
end
