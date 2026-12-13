require "test_helper"

class Agent::FormChoicesTest < ActiveSupport::TestCase
  setup do
    @amy = users(:amy_acme)
  end

  test "an agent's tools are the person's connected accounts, and the tools to connect are the services they haven't connected" do
    gmail = @amy.connections.create!(integration_key: "gmail", access_token: "secret", status: :connected)
    choices = Agent::FormChoices.new(@amy)

    assert_equal [ gmail ], choices.tools
    assert_not_includes choices.tools_to_connect.map(&:key), "gmail"
    assert_equal @amy.unconnected_integrations.map(&:key) - [ "gmail" ], choices.tools_to_connect.map(&:key)
  end

  test "the projects the agent may be shared in are the ones the person sees" do
    assert_equal @amy.visible_projects.alphabetically.pluck(:name, :id), Agent::FormChoices.new(@amy).projects
  end

  test "only an owner is offered the Teams answer, checked when the page was asked for it" do
    agents(:daily_summary).update!(project: projects(:budget))
    teams_place = @amy.account.create_teams_place!(tenant_id: "tenant-acme", name: "Acme", agent: agents(:daily_summary), added_by: @amy)

    assert_equal teams_place, Agent::FormChoices.new(@amy, answering_in_teams: true).teams_place
    assert Agent::FormChoices.new(@amy, answering_in_teams: true).answering_in_teams?
    assert_nil Agent::FormChoices.new(users(:mike_acme)).teams_place
  end

  test "the model picker is offered only while some model is available" do
    assert Agent::FormChoices.new(@amy).model_picker

    with_chat_models [] do
      assert_nil Agent::FormChoices.new(@amy).model_picker
    end
  end
end
