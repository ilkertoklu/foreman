require "test_helper"

class Agent::RecipeSetupTest < ActiveSupport::TestCase
  setup do
    @user = users(:amy_acme)
  end

  test "a weekly recipe asks for a day and a time" do
    setup = Agent::RecipeSetup.new(@user, "stale_issues")

    assert setup.asks_for_a_time?
    assert setup.asks_for_a_day?
    assert_equal %i[ time_of_day day_of_week ], setup.asked
  end

  test "a monthly recipe asks only for a time" do
    setup = Agent::RecipeSetup.new(@user, "contract_renewals")

    assert setup.asks_for_a_time?
    assert_not setup.asks_for_a_day?
  end

  test "an hourly recipe and a webhook recipe ask for no time" do
    assert_not Agent::RecipeSetup.new(@user, "issues_from_bug_reports").asks_for_a_time?
    assert_not Agent::RecipeSetup.new(@user, "answers_from_code").asks_for_a_time?
  end

  test "recipes to try lead with the ones everyone has a use for, each saying which tool it still needs" do
    picks = Agent::RecipeSetup.to_try_for(@user)

    assert_equal Agent::RecipeSetup::TO_TRY, picks.size
    assert_equal Agent::RecipeSetup::FOR_EVERYONE.first(Agent::RecipeSetup::TO_TRY), picks.map(&:key)
    assert_equal "Calendar", picks.first.unconnected_slots.first.label
    assert_empty picks.find { it.recipe.slots.none? }.unconnected_slots
  end

  test "recipes to try put the ones the person's tools already cover first" do
    @user.connections.create!(integration_key: "github", status: :connected, access_token: "t")

    first = Agent::RecipeSetup.to_try_for(@user).first

    assert_equal "standup_note", first.key
    assert first.ready?
  end

  test "a recipe starts with the creator's connections that fill its slots" do
    gmail = @user.connections.create!(integration_key: "gmail", access_token: "secret", status: :connected)
    @user.connections.create!(integration_key: "hubspot", access_token: "secret", status: :connected)

    with_oauth_apps :google do
      assert_equal [ gmail.id ], Agent::RecipeSetup.new(@user, "unanswered_emails").agent.connection_ids
      assert_empty Agent::RecipeSetup.new(@user, "invoice_summary").agent.connection_ids
    end
  end

  test "a tool picked for two slots is listed once, and only a slot with more than one tool to choose from offers a choice" do
    @user.connections.create!(integration_key: "microsoft", access_token: "secret", status: :connected)

    with_oauth_apps :google, :microsoft do
      setup = Agent::RecipeSetup.new(@user, "customer_meeting_prep")
      assert_equal [ "microsoft" ], setup.slots_each_tool_once.map { it.picked.key }
      assert_equal %w[ calendar mailbox ], setup.choosable_slots.map(&:key)
    end

    with_oauth_apps :microsoft do
      assert_empty Agent::RecipeSetup.new(@user, "customer_meeting_prep").choosable_slots
    end
  end

  test "every recipe makes an agent that saves as it is, or once its watch has a connection and inputs" do
    Agent::Recipe.all.each do |recipe|
      agent = Agent::RecipeSetup.new(users(:amy_acme), recipe.key).agent

      if agent.watch_preset
        assert_not agent.valid?, recipe.key
        assert_equal [ :watch_preset ], agent.errors.attribute_names, recipe.key
      else
        assert agent.valid?, recipe.key
      end
    end
  end
end
