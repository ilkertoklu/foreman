require "test_helper"

class NavigationNamesChannelTest < ActionCable::Channel::TestCase
  setup do
    @stream = Turbo::StreamsChannel.signed_stream_name([ users(:amy_acme), :navigation_names ])
  end

  test "a person hears the names of their own accounts, guests too" do
    stub_connection current_identity: identities(:amy)
    subscribe signed_stream_name: @stream
    assert subscription.confirmed?

    stub_connection current_identity: identities(:customer)
    subscribe signed_stream_name: Turbo::StreamsChannel.signed_stream_name([ users(:customer_acme), :navigation_names ])
    assert subscription.confirmed?
  end

  test "the account names catch up once the stream is live only if they changed since the page showed them" do
    stub_connection current_identity: identities(:amy)
    subscribe signed_stream_name: @stream

    perform :catch_up, shown: users(:amy_acme).navigation_names_version
    assert_empty transmissions

    shown = users(:amy_acme).navigation_names_version
    Account.where(id: accounts(:acme).id).update_all(name: "Atlas Grocers")
    perform :catch_up, shown: shown
    assert_turbo_stream action: "update", targets: "[data-account-name]" do
      assert_select "template", text: "Atlas Grocers"
    end
    assert_turbo_stream action: "replace", target: dom_id(accounts(:acme), :menu) do
      assert_select "template", text: /Atlas Grocers/
    end
    assert_select "turbo-stream:not([data-sent-at])", count: 0
  end

  test "a project renamed while the stream was away catches up too" do
    stub_connection current_identity: identities(:amy)
    subscribe signed_stream_name: @stream

    shown = users(:amy_acme).navigation_names_version
    Project.where(id: projects(:budget).id).update_all(name: "2027 budget")
    perform :catch_up, shown: shown
    assert_turbo_stream action: "update", targets: "[data-project-name='#{projects(:budget).id}']" do
      assert_select "template", text: "2027 budget"
    end
    assert_select "turbo-stream:not([data-sent-at])", count: 0
  end

  test "an agent renamed while the stream was away catches up too" do
    stub_connection current_identity: identities(:amy)
    subscribe signed_stream_name: @stream

    shown = users(:amy_acme).navigation_names_version
    Agent.where(id: agents(:daily_summary).id).update_all(name: "Morning summary")
    perform :catch_up, shown: shown
    assert_turbo_stream action: "update", targets: "[data-agent-name='#{agents(:daily_summary).id}']" do
      assert_select "template", text: "Morning summary"
    end
  end

  test "nobody else does, nor the person once they've left, nor through another of their streams" do
    stub_connection current_identity: identities(:mike)
    subscribe signed_stream_name: @stream
    assert subscription.rejected?

    stub_connection current_identity: identities(:amy)
    subscribe signed_stream_name: Turbo::StreamsChannel.signed_stream_name([ users(:amy_acme), :decisions ])
    assert subscription.rejected?

    users(:amy_acme).update_column :deactivated_at, Time.current
    subscribe signed_stream_name: @stream
    assert subscription.rejected?
  end
end
