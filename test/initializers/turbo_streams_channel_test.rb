require "test_helper"

class TurboStreamsChannelTest < ActionCable::Channel::TestCase
  tests Turbo::StreamsChannel

  test "subscribing to Turbo's own channel, which checks only a signature that never expires, is refused" do
    chat = users(:amy_acme).chats.start("Hello", model: ChatModel.default_for(users(:amy_acme)))
    stub_connection current_identity: identities(:zoe)

    subscribe signed_stream_name: Turbo::StreamsChannel.signed_stream_name([ chat, :messages ])

    assert subscription.rejected?
  end

  test "a guest gets nothing on Turbo's own channel, even with a project page's stream name" do
    stub_connection current_identity: identities(:customer)
    subscribe signed_stream_name: Turbo::StreamsChannel.signed_stream_name(projects(:budget))

    assert subscription.rejected?
  end
end
