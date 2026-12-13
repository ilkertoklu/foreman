require "test_helper"

class Agents::RecipesControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
  end

  test "before the first agent, the new agent page asks what it should do, with examples, then offers recipes for you and by team" do
    users(:amy_acme).agents.destroy_all
    get agents_recipes_path

    assert_select "h1", "What should your agent do?"
    assert_select "form[action=?] textarea[name='chat[content]']", chats_path, text: ChatsHelper::AGENT_REQUEST
    assert_select "button.agent-start__example[data-suggestions-text-param^=?]", ChatsHelper::AGENT_REQUEST, count: AgentsHelper::EXAMPLE_REQUESTS.size
    assert_select "a#agent_blank[href=?]", new_agent_path
    assert_select "#recipes_for_you ~ .recipe-cards .recipe-card", Agent::RecipeGallery::PICKS_FOR_YOU
    Agent::Recipe.categories.each do |category|
      assert_select ".recipe-category", text: /#{category.name}\s+#{category.persona}/ do
        assert_select ".recipe-category__pick", [ category.recipes.size, Agent::RecipeGallery::PICKS_PER_CATEGORY ].min
        assert_select "a.recipe-category__all[href=?]", agents_recipes_path(category: category.key), text: /All #{category.recipes.size} recipes/
      end
    end
    assert_select "a#all_recipes[href=?]", agents_recipes_path(category: "all"), text: "All recipes"
    assert_select ".recipe-gallery__count", "#{Agent::Recipe.all.size} recipes"
  end

  test "once someone has an agent, the new agent page offers only the recipes for them and a way to all of them" do
    get agents_recipes_path

    assert_select "form[action=?] textarea[name='chat[content]']", chats_path, text: ChatsHelper::AGENT_REQUEST
    assert_select ".agent-start__example", count: 0
    assert_select "#recipes_for_you ~ .recipe-cards .recipe-card", Agent::RecipeGallery::PICKS_FOR_YOU
    assert_select ".recipe-category", count: 0
    assert_select "a#all_recipes[href=?][data-turbo-frame=recipe_gallery]", agents_recipes_path(category: "all"), text: "All recipes"
  end

  test "the recipes picked for you say which tool to connect, or which one they already use" do
    with_oauth_apps(:google) { get agents_recipes_path }
    assert_equal %w[ morning_briefing inbox_triage email_reply_drafts ], css_select("#recipes_for_you ~ .recipe-cards .recipe-card__link").map { it["id"].delete_prefix("recipe_") }
    assert_select "#recipes_for_you ~ .recipe-cards .recipe-card", text: /Morning briefing/ do
      assert_select ".recipe-card__credit", "Connect Google Calendar"
    end

    users(:amy_acme).connections.create!(integration_key: "gmail", access_token: "secret", status: :connected)
    with_oauth_apps(:google) { get agents_recipes_path }
    assert_select "#recipes_for_you ~ .recipe-cards .recipe-card", text: /Inbox triage/ do
      assert_select ".recipe-card__credit", "Gmail connected"
    end
  end

  test "an area shows all its recipes, with the other areas a link away, and all of them by area" do
    get agents_recipes_path(category: "support")

    assert_select ".recipe-gallery__areas a[aria-current=page]", count: 1, text: "Support"
    support = Agent::Recipe::CATEGORIES.fetch("support")
    assert_select ".recipe-card", support.recipes.size
    assert_select "h3", /Support\s+Help desk · #{support.recipes.size} recipes/

    get agents_recipes_path(category: "all")
    assert_select ".recipe-card", Agent::Recipe.all.size

    users(:amy_acme).agents.destroy_all
    get agents_recipes_path(category: "astronaut")
    assert_select ".recipe-gallery__areas", count: 0
    assert_select ".recipe-category", Agent::Recipe.categories.size
  end

  test "a recipe card says in words when it runs, the tools it works with and what it still needs, and its name opens it" do
    get agents_recipes_path(category: "operations")

    brief = css_select(".recipe-card").find { it.at_css(".recipe-card__link").text == "Morning briefing" }
    assert_equal [ "Every weekday at 08:30", "Outlook or Google Calendar", "Outlook or Gmail", "Needs calendar and mailbox" ],
      brief.css(".recipe-card__credit").map { it.text.squish }
    assert_select ".recipe-card", text: /Morning briefing/ do
      assert_select ".recipe-card__state", "Needs calendar and mailbox"
      assert_select ".recipe-card__credits img, .recipe-card__credits svg", count: 0
      assert_select "a[href=?]", new_agents_recipe_setup_path("morning_briefing"), "Morning briefing"
    end
    assert_select ".recipe-card", text: /Inbox triage/ do
      assert_select ".recipe-card__credit", "New email"
      assert_select ".recipe-card__credit", "Outlook or Gmail"
    end
  end
end
