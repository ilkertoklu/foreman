require "test_helper"

class ChatStreamChannelTest < ActionCable::Channel::TestCase
  setup do
    @chat = users(:amy_acme).chats.start("Hello", model: ChatModel.default_for(users(:amy_acme)))
    @stream = Turbo::StreamsChannel.signed_stream_name([ @chat, :messages ])
  end

  test "the creator receives the chat's updates" do
    stub_connection current_identity: identities(:amy)
    subscribe signed_stream_name: @stream

    assert subscription.confirmed?
  end

  test "a page catches up on what was broadcast while it loaded once its stream is live" do
    stub_connection current_identity: identities(:amy)
    subscribe signed_stream_name: @stream
    assert_empty transmissions

    perform :catch_up

    assert_select "turbo-stream[action=replace][target=messages][method=morph][data-sent-at]" do
      assert_select ".message__text", text: "Hello"
    end
  end

  test "a stream that stays live through page refreshes catches up on the chat as it is now, not as it was when it subscribed" do
    @chat.update_columns(status: "idle")
    stub_connection current_identity: identities(:amy)
    subscribe signed_stream_name: @stream

    @chat.update_columns(status: "responding")
    perform :catch_up

    assert_select "turbo-stream[target=#{dom_id(@chat, :status)}] .chat-status--responding"
  end

  test "a teammate receives them only while the chat is in a project" do
    stub_connection current_identity: identities(:mike)

    subscribe signed_stream_name: @stream
    assert subscription.rejected?

    @chat.update!(project: projects(:budget))
    subscribe signed_stream_name: @stream
    assert subscription.confirmed?
  end

  test "a teammate who sees a shared agent's project receives its runs' updates, a guest of that project doesn't" do
    agent = agents(:daily_summary)
    agent.update!(project: projects(:budget))
    stream = Turbo::StreamsChannel.signed_stream_name([ agent.run_later, :messages ])

    stub_connection current_identity: identities(:mike)
    subscribe signed_stream_name: stream
    assert subscription.confirmed?

    stub_connection current_identity: identities(:customer)
    subscribe signed_stream_name: stream
    assert subscription.rejected?
  end

  test "someone from another account never does" do
    @chat.update!(project: projects(:budget))
    stub_connection current_identity: identities(:zoe)

    subscribe signed_stream_name: @stream
    assert subscription.rejected?
  end

  test "a removed member is refused when their streams reconnect" do
    @chat.update!(project: projects(:budget))
    users(:mike_acme).deactivate
    stub_connection current_identity: identities(:mike)

    subscribe signed_stream_name: @stream
    assert subscription.rejected?
  end

  test "a person's own stream of the chat is theirs alone, and doesn't repeat the catch-up" do
    @chat.update!(project: projects(:budget))
    own = Turbo::StreamsChannel.signed_stream_name([ @chat, :messages, users(:amy_acme) ])

    stub_connection current_identity: identities(:amy)
    subscribe signed_stream_name: own
    perform :catch_up
    assert subscription.confirmed?
    assert_empty transmissions

    stub_connection current_identity: identities(:mike)
    subscribe signed_stream_name: own
    assert subscription.rejected?
  end

  test "a run's approver opens their own stream of its chat, where what waits on them comes drawn for them, and no one else's" do
    agent = agents(:daily_summary)
    agent.update_approvers [ users(:amy_acme), users(:mike_acme) ]
    run = agent.run_later
    stub_connection current_identity: identities(:mike)

    subscribe signed_stream_name: Turbo::StreamsChannel.signed_stream_name([ run, :messages, users(:mike_acme) ])
    assert subscription.confirmed?

    subscribe signed_stream_name: Turbo::StreamsChannel.signed_stream_name([ run, :messages, users(:amy_acme) ])
    assert subscription.rejected?
  end

  test "the catch-up draws the waiting line for whoever subscribes: amber to the approver who answers, quiet to the run's creator" do
    agent = agents(:daily_summary)
    agent.update_approvers [ users(:mike_acme) ]
    stub_replies tool_call(:ask_person, question: "Which price?", options: [ { label: "List" }, { label: "Sale" } ], recommended: 0), "OK."
    run = agent.run_later.tap { respond(it) }
    stream = Turbo::StreamsChannel.signed_stream_name([ run, :messages ])

    stub_connection current_identity: identities(:mike)
    subscribe signed_stream_name: stream
    perform :catch_up
    assert_equal "Waiting for your answer.", waiting_line(transmissions.last).text
    assert_not waiting_line(transmissions.last).classes.include?("chat-status__waiting--others")

    stub_connection current_identity: identities(:amy)
    subscribe signed_stream_name: stream
    perform :catch_up
    assert_equal "Waiting for Mike Davis to answer before it can go on.", waiting_line(transmissions.last).text
    assert_includes waiting_line(transmissions.last).classes, "chat-status__waiting--others"
  end

  test "the catch-up keeps back a teammate's tool results" do
    connect_fake_tools(users(:amy_acme))
    @chat.update!(project: projects(:budget))
    stub_replies tool_call(:fake_tools_search_documents, query: "sales"), "The report is ready."
    @chat.post("Q3 sales?")
    respond(@chat)

    stub_connection current_identity: identities(:mike)
    subscribe signed_stream_name: @stream
    perform :catch_up
    assert_not_includes transmissions.last, "drive.corp.example"

    stub_connection current_identity: identities(:amy)
    subscribe signed_stream_name: @stream
    perform :catch_up
    assert_select ".sources__link[href='https://drive.corp.example/docs/q3-sales']"
  end

  test "a guest follows a chat shown to them on the guests' stream, caught up in the guest view" do
    start_a_project_chat_with_a_guest
    @chat.show_to_guests
    stub_connection current_identity: @identity
    subscribe signed_stream_name: @guests_stream
    perform :catch_up

    assert subscription.confirmed?
    assert_select ".message__text", text: "Hello"
    assert_select ".chat-status__actions", count: 0
    assert_not_includes transmissions.last, "Try again"
  end

  test "a guest gets nothing of a chat not shown to them" do
    start_a_project_chat_with_a_guest
    stub_connection current_identity: @identity
    subscribe signed_stream_name: @guests_stream

    assert subscription.rejected?
  end

  test "a guest never gets the readers' stream or anyone's own" do
    start_a_project_chat_with_a_guest
    @chat.show_to_guests
    stub_connection current_identity: @identity

    subscribe signed_stream_name: Turbo::StreamsChannel.signed_stream_name([ @chat, :messages ])
    assert subscription.rejected?

    subscribe signed_stream_name: Turbo::StreamsChannel.signed_stream_name([ @chat, :messages, @guest ])
    assert subscription.rejected?
  end

  test "a guest made from a former member can't reuse the stream names their old pages held" do
    start_a_project_chat_with_a_guest
    @chat.show_to_guests
    member = accounts(:acme).users.create!(identity: Identity.create!(email_address: "former@acme.example"), name: "Former Member")
    captured = [ [ @chat, :messages ], [ @chat, :messages, member ], [ projects(:budget) ] ].map { Turbo::StreamsChannel.signed_stream_name(it) }
    member.deactivate
    accounts(:acme).invite_guests([ member.identity ], to: projects(:budget), by: users(:amy_acme))
    stub_connection current_identity: member.identity

    captured.each do |name|
      subscribe signed_stream_name: name
      assert subscription.rejected?
    end
  end

  test "only a chat's stream name is followed here, not another record's that shares its id" do
    start_a_project_chat_with_a_guest
    project = projects(:budget)
    ActiveRecord::Base.connection.disable_referential_integrity do
      Message.where(chat_id: @chat.id).update_all(chat_id: project.id)
      Chat.where(id: @chat.id).update_all(id: project.id)
    end
    stub_connection current_identity: identities(:amy)
    subscribe signed_stream_name: Turbo::StreamsChannel.signed_stream_name(project)

    assert subscription.rejected?
  end

  test "a member doesn't follow the guests' stream" do
    start_a_project_chat_with_a_guest
    @chat.show_to_guests
    stub_connection current_identity: identities(:mike)
    subscribe signed_stream_name: @guests_stream

    assert subscription.rejected?
  end

  private
    def waiting_line(transmission)
      Nokogiri::HTML5.fragment(transmission).at_css(".chat-status__waiting")
    end

    def start_a_project_chat_with_a_guest
      @identity = identities(:customer)
      @guest = users(:customer_acme)
      @chat = users(:amy_acme).chats.start("Hello", model: ChatModel.default_for(users(:amy_acme)), project: projects(:budget))
      @guests_stream = Turbo::StreamsChannel.signed_stream_name([ @chat, :messages, :guests ])
    end
end
