require "test_helper"

class AgentRunsChannelTest < ActionCable::Channel::TestCase
  setup do
    @agent = agents(:daily_summary)
    @stream = Turbo::StreamsChannel.signed_stream_name([ @agent, :runs, users(:amy_acme) ])
  end

  test "the agent's creator follows its runs" do
    stub_connection current_identity: identities(:amy)
    subscribe signed_stream_name: @stream

    assert subscription.confirmed?
  end

  test "the runs on the follower's page and the face and state line above them catch up once the stream is live" do
    runs = 2.times.map { @agent.run_later }
    stub_connection current_identity: identities(:amy)

    subscribe signed_stream_name: @stream
    perform :catch_up
    assert_select "turbo-stream[action=replace][target=runs][method=morph][data-sent-at]"
    assert_select "turbo-stream[action=replace][target=?][method=morph][data-sent-at] .agent-face--pondering", dom_id(@agent, :titles)
    assert_equal runs.reverse.map { dom_id(it) }, css_select("article").map { it["id"] }

    stub_const(Paginated, :PER_PAGE, 1) do
      subscribe signed_stream_name: @stream, page: 2
      perform :catch_up
    end
    assert_equal [ dom_id(runs.first) ], css_select("article").map { it["id"] }
  end

  test "a teammate doesn't, nor does its former creator once the agent is handed over" do
    stub_connection current_identity: identities(:mike)
    subscribe signed_stream_name: Turbo::StreamsChannel.signed_stream_name([ @agent, :runs, users(:mike_acme) ])
    assert subscription.rejected?

    @agent.hand_to users(:mike_acme)
    stub_connection current_identity: identities(:amy)
    subscribe signed_stream_name: @stream
    assert subscription.rejected?
  end

  test "someone who sees the agent's project follows its runs, as its page shows them" do
    @agent.update!(project: projects(:budget))
    stub_connection current_identity: identities(:mike)
    subscribe signed_stream_name: Turbo::StreamsChannel.signed_stream_name([ @agent, :runs, users(:mike_acme) ])

    assert subscription.confirmed?
  end

  test "a guest of the agent's project doesn't" do
    @agent.update!(project: projects(:budget))
    stub_connection current_identity: identities(:customer)
    subscribe signed_stream_name: Turbo::StreamsChannel.signed_stream_name([ @agent, :runs, users(:customer_acme) ])

    assert subscription.rejected?
  end

  test "someone from another account doesn't" do
    stub_connection current_identity: identities(:zoe)
    subscribe signed_stream_name: @stream

    assert subscription.rejected?
  end

  test "the agent's own stream name isn't its runs" do
    stub_connection current_identity: identities(:amy)
    subscribe signed_stream_name: Turbo::StreamsChannel.signed_stream_name(@agent)

    assert subscription.rejected?
  end

  test "an approver follows its runs too, on a stream of their own" do
    @agent.update_approvers [ users(:amy_acme), users(:mike_acme) ]
    stub_connection current_identity: identities(:mike)
    subscribe signed_stream_name: Turbo::StreamsChannel.signed_stream_name([ @agent, :runs, users(:mike_acme) ])

    assert subscription.confirmed?
  end

  test "nobody opens another follower's stream, nor one meant for no one" do
    @agent.update_approvers [ users(:amy_acme), users(:mike_acme) ]
    stub_connection current_identity: identities(:mike)

    [ @stream, Turbo::StreamsChannel.signed_stream_name([ @agent, :runs ]) ].each do |stream|
      subscribe signed_stream_name: stream
      assert subscription.rejected?
    end
  end

  test "a chat's stream name doesn't open an agent's runs" do
    chat = users(:amy_acme).chats.start("Hello", model: ChatModel.default_for(users(:amy_acme)))
    stub_connection current_identity: identities(:amy)
    subscribe signed_stream_name: Turbo::StreamsChannel.signed_stream_name([ chat, :messages ])

    assert subscription.rejected?
  end
end
