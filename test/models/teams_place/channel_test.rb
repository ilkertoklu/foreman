require "test_helper"

class TeamsPlace::ChannelTest < ActiveSupport::TestCase
  setup do
    @agent = agents(:daily_summary)
    @agent.update!(project: projects(:budget))
    @place = accounts(:acme).create_teams_place!(tenant_id: "tenant-acme", name: "Acme", agent: @agent, added_by: users(:amy_acme))
  end

  test "a channel chosen again is the same channel, under the name it was chosen with" do
    channel = @place.channels.choose("T1|19:d@thread.tacv2|Support › General")
    channel.update!(agent: @agent)

    again = @place.channels.choose("T1|19:d@thread.tacv2|Support › Announcements")
    assert_equal [ channel, "Support › Announcements" ], [ again, again.name ]
  end
end
