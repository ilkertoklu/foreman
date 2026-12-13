require "test_helper"

class FirstAgentTest < ActiveSupport::TestCase
  setup do
    @user = users(:mike_acme)
  end

  test "the wizard moves from the role to the pick to the setup, ignoring what it doesn't offer" do
    assert_equal 1, FirstAgent.new(@user).step
    assert_equal 1, FirstAgent.new(@user, role: "astronaut").step
    assert_equal 2, FirstAgent.new(@user, role: "sales").step
    assert_equal 3, FirstAgent.new(@user, role: "sales", recipe: "unanswered_emails").step
    assert_equal 1, FirstAgent.new(@user, recipe: "proposal_draft").step
    assert FirstAgent.new(@user, role: "sales", recipe: "unanswered_emails").on_last_step?
    assert_not FirstAgent.new(@user, role: "sales").on_last_step?
  end

  test "every role offers recipes that start by themselves" do
    with_oauth_apps :google, :microsoft do
      FirstAgent::ROLES.each_key do |role|
        assert_not_empty FirstAgent.new(@user, role: role).picks, role
        FirstAgent.recipes_for(role).each { assert_includes %w[ schedule watch new_mail ], it.trigger, it.key }
      end
    end
  end

  test "a role offers at most four recipes, leaving out those whose tools can't be connected" do
    picks = FirstAgent.new(@user, role: "founder").picks
    assert_operator picks.size, :<=, FirstAgent::PICKS_PER_ROLE

    unavailable = Integration.all.reject(&:available?).map(&:key)
    picks.each do |recipe|
      recipe.slots.each { |slot| assert (slot.integration_keys - unavailable).any?, recipe.key }
    end
  end

  test "a recipe uses the tool already connected, or the one that covers most of what it needs" do
    reviews = FirstAgent.new(@user, role: "software", recipe: "pending_reviews")
    assert_equal %w[ github ], reviews.tools.map(&:key)
    assert_equal %w[ github ], reviews.missing_tools.map(&:key)

    @user.connections.create!(integration_key: "gitlab", access_token: "t", status: :connected)
    reviews = FirstAgent.new(@user, role: "software", recipe: "pending_reviews")
    assert_equal %w[ gitlab ], reviews.tools.map(&:key)
    assert_empty reviews.missing_tools
  end

  test "the agent takes only the answers its recipe asks for" do
    weekly = FirstAgent.new(@user, role: "founder", recipe: "weekly_team_update").agent(time_of_day: "11:30", day_of_week: "4", instructions: "Do something else")
    assert_equal "11:30", weekly.time_of_day
    assert_equal 4, weekly.day_of_week
    assert_equal Agent::Recipe.find("weekly_team_update").instructions, weekly.instructions

    daily = FirstAgent.new(@user, role: "sales", recipe: "customer_meeting_prep").agent(time_of_day: "07:45", day_of_week: "4")
    assert_equal "07:45", daily.time_of_day
    assert_equal "weekdays", daily.frequency
    assert_not_equal 4, daily.day_of_week

    watching = FirstAgent.new(@user, role: "sales", recipe: "email_reply_drafts").agent(watch_preset_inputs: { "gmail_query" => "from:buyer@example.com" }, time_of_day: "06:15")
    assert_equal "from:buyer@example.com", watching.watch_preset_input("gmail_query")
    assert_equal Agent.new.time_of_day, watching.time_of_day
  end

  test "sales starts with the stale deals recipe once HubSpot can be connected" do
    with_oauth_apps :hubspot do
      assert_equal "stale_deals", FirstAgent.new(@user, role: "sales").picks.first.key
      assert_equal %w[ hubspot ], FirstAgent.new(@user, role: "sales", recipe: "stale_deals").missing_tools.map(&:key)
    end
  end
end
