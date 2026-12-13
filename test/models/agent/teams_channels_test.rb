require "test_helper"

class Agent::TeamsChannelsTest < ActiveSupport::TestCase
  setup do
    stub_oauth_apps :microsoft
    @amy = users(:amy_acme)
  end

  test "lists the person's channels as choices" do
    connect_microsoft @amy
    @stubs.get("https://graph.microsoft.com/v1.0/me/joinedTeams") { [ 200, { "Content-Type" => "application/json" }, { value: [ { id: "T1", displayName: "Sales" } ] }.to_json ] }
    @stubs.get("https://graph.microsoft.com/v1.0/teams/T1/channels") { [ 200, { "Content-Type" => "application/json" }, { value: [ { id: "C1", displayName: "General" } ] }.to_json ] }

    assert_equal [ [ "Sales › General", "T1|C1|Sales › General" ] ], Agent::TeamsChannels.new(@amy).to_a
  end

  test "an unreachable Microsoft 365 leaves the list empty, so the form still opens" do
    connect_microsoft @amy
    @stubs.get("https://graph.microsoft.com/v1.0/me/joinedTeams") { [ 503, { "Content-Type" => "application/json" }, "{}" ] }

    assert_empty Agent::TeamsChannels.new(@amy).to_a
  end

  test "without a Microsoft connection there is nothing to list" do
    assert_empty Agent::TeamsChannels.new(@amy).to_a
  end
end
