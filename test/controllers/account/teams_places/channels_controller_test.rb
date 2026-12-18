require "test_helper"

class Account::TeamsPlaces::ChannelsControllerTest < ActionDispatch::IntegrationTest
  setup do
    stub_oauth_apps :microsoft
    within_account accounts(:acme)
    sign_in_as identities(:amy)
    @agent = agents(:github_triage)
    @agent.update!(project: projects(:budget))
    @place = accounts(:acme).create_teams_place!(tenant_id: "tenant-acme", name: "Acme Inc.")
  end

  test "an owner gives one of their Teams channels to another shared agent, and takes it back" do
    connection = connect_microsoft(users(:amy_acme))
    @stubs.get("https://graph.microsoft.com/v1.0/me/joinedTeams") { [ 200, { "Content-Type" => "application/json" }, { value: [ { id: "T1", displayName: "Support" } ] }.to_json ] }
    @stubs.get("https://graph.microsoft.com/v1.0/teams/T1/channels") { [ 200, { "Content-Type" => "application/json" }, { value: [ { id: "19:d@thread.tacv2", displayName: "General" } ] }.to_json ] }

    get new_account_teams_place_channel_path
    assert_select "select[name='channel[channel]'] option[value=?]", "T1|19:d@thread.tacv2|Support › General"
    assert_select "select[name='channel[agent_id]'] option[value=?]", @agent.id.to_s

    post account_teams_place_channels_path, params: { channel: { channel: "T1|19:d@thread.tacv2|Support › General", agent_id: @agent.id } }
    assert_redirected_to account_apps_path(anchor: "teams")
    channel = @place.channels.sole
    assert_equal [ "19:d@thread.tacv2", "Support › General", @agent ], [ channel.channel_id, channel.name, channel.agent ]
    assert_equal @agent, @place.agent_for("19:d@thread.tacv2")

    get account_apps_path
    assert_select "#teams_channels .settings__row", /Support › General.*#{@agent.name}/m

    delete account_teams_place_channel_path(channel)
    assert_empty @place.channels
  end

  test "a personal agent can't take a channel" do
    post account_teams_place_channels_path, params: { channel: { channel: "T1|19:d@thread.tacv2|Support › General", agent_id: agents(:invoices).id } }

    assert_empty @place.channels
    assert_equal "Choose a channel and an agent.", flash[:alert]
  end

  test "without Microsoft 365 connected, the form says to connect it" do
    get new_account_teams_place_channel_path

    assert_select "a[href=?]", connections_path(service: "microsoft"), "Connect Microsoft 365"
  end

  test "members can't give a channel to an agent or take one back" do
    channel = @place.channels.create!(channel_id: "19:d@thread.tacv2", name: "Support › General", agent: @agent)
    sign_in_as identities(:mike)

    post account_teams_place_channels_path, params: { channel: { channel: "T1|19:e@thread.tacv2|Support › Billing", agent_id: @agent.id } }
    assert_response :forbidden

    delete account_teams_place_channel_path(channel)
    assert_response :forbidden

    assert_equal [ channel ], @place.channels.reload
  end
end
