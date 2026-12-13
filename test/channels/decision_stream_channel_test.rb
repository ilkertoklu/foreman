require "test_helper"

class DecisionStreamChannelTest < ActionCable::Channel::TestCase
  setup do
    @stream = Turbo::StreamsChannel.signed_stream_name([ users(:amy_acme), :decisions ])
  end

  test "a person receives their own decisions" do
    stub_connection current_identity: identities(:amy)
    subscribe signed_stream_name: @stream

    assert subscription.confirmed?
  end

  test "the count catches up once the stream is live only if it changed since the page showed it" do
    stub_connection current_identity: identities(:amy)
    subscribe signed_stream_name: @stream

    perform :catch_up, shown: "0"
    assert_empty transmissions

    perform :catch_up, shown: "2"
    assert_turbo_stream action: "replace", targets: ".decisions-count" do
      assert_select "template", text: /None waiting/
    end
    assert_select "turbo-stream:not([data-sent-at])", count: 0
  end

  test "the queue refreshes once the stream is live only if it changed since the page showed it" do
    stub_connection current_identity: identities(:amy)
    subscribe signed_stream_name: Turbo::StreamsChannel.signed_stream_name([ users(:amy_acme), :decision_queue ])

    perform :catch_up, shown: Decision::Queue.new(users(:amy_acme)).version
    assert_empty transmissions

    perform :catch_up, shown: "an older queue"
    assert_dom_equal %(<turbo-stream action="refresh"></turbo-stream>), transmissions.sole
  end

  test "nobody else does, nor the person once they've left" do
    stub_connection current_identity: identities(:mike)
    subscribe signed_stream_name: @stream
    assert subscription.rejected?

    users(:amy_acme).update!(deactivated_at: Time.current)
    stub_connection current_identity: identities(:amy)
    subscribe signed_stream_name: @stream
    assert subscription.rejected?
  end

  test "a guest has no decisions to follow" do
    stub_connection current_identity: identities(:customer)
    subscribe signed_stream_name: Turbo::StreamsChannel.signed_stream_name([ users(:customer_acme), :decisions ])

    assert subscription.rejected?
  end
end
