require "test_helper"

class Agent::TeamsAnsweringTest < ActiveSupport::TestCase
  test "taking an agent out of its project stops it answering in Teams and in its channels" do
    agent = agents(:daily_summary)
    agent.update!(project: projects(:budget))
    place = accounts(:acme).create_teams_place!(tenant_id: "tenant-acme", name: "Acme Inc.", agent: agent)
    place.channels.create!(channel_id: "19:d", name: "Support › General", agent: agent)

    agent.update!(project: nil)

    assert_nil place.reload.agent
    assert_empty place.channels
  end

  test "deleting an agent's project stops it answering in Teams and in its channels, and Teams can still be added again" do
    agent = agents(:daily_summary)
    agent.update!(project: projects(:budget))
    place = accounts(:acme).create_teams_place!(tenant_id: "tenant-acme", name: "Acme Inc.", agent: agent)
    place.channels.create!(channel_id: "19:d", name: "Support › General", agent: agent)

    projects(:budget).destroy!

    assert_nil place.reload.agent
    assert_empty place.channels
    assert accounts(:acme).connect_teams(MicrosoftSignIn::Organization.new(tenant_id: "tenant-acme", name: "Acme Holding"), by: users(:amy_acme))
  end

  test "an agent answers in Teams only from a project, and stops when told" do
    place = accounts(:acme).create_teams_place!(tenant_id: "tenant-acme", name: "Acme Inc.")
    agent = agents(:daily_summary)

    assert_not agent.can_answer_in_teams?
    assert_not agent.answer_in_teams
    assert_includes agent.errors[:project], "must be chosen. Only an agent in a project can answer in Teams"
    assert_nil place.reload.agent

    agent.update!(project: projects(:budget))
    assert agent.can_answer_in_teams?
    assert agent.answer_in_teams
    assert agent.answers_in_teams?
    assert_equal agent, place.reload.agent

    agent.stop_answering_in_teams
    assert_nil place.reload.agent
  end

  test "an account without Teams says so" do
    agent = agents(:daily_summary).tap { it.update!(project: projects(:budget)) }

    assert_not agent.can_answer_in_teams?
    assert_not agent.answer_in_teams
    assert_includes agent.errors[:base], "Teams hasn’t been added to this account yet."
  end
end
