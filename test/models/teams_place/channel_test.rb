require "test_helper"

class TeamsPlace::ChannelTest < ActiveSupport::TestCase
  setup do
    @agent = agents(:daily_summary)
    @agent.update!(project: projects(:budget))
    @place = accounts(:acme).create_teams_place!(tenant_id: "tenant-acme", name: "Acme", agent: @agent, added_by: users(:amy_acme))
  end

  test "a channel chosen again is the same channel, under the name it was chosen with" do
    channel = @place.channels.choose("T1|19:d@thread.tacv2|Support › General", agent_id: @agent.id)

    again = @place.channels.choose("T1|19:d@thread.tacv2|Support › Announcements", agent_id: @agent.id)
    assert_equal [ channel, "Support › Announcements" ], [ again, again.name ]
  end

  test "a channel chosen from two pages at once is one channel" do
    chosen_on_the_other_page = -> { TeamsPlace.find(@place.id).channels.create!(channel_id: "19:d@thread.tacv2", name: "Support › General", agent: @agent) }

    racing(chosen_on_the_other_page) { @place.channels.choose("T1|19:d@thread.tacv2|Support › Announcements", agent_id: @agent.id) }

    assert_equal "Support › Announcements", @place.channels.reload.sole.name
  end
end
