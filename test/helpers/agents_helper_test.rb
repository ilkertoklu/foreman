require "test_helper"

class AgentsHelperTest < ActionView::TestCase
  include ConnectionsHelper

  test "a recipe to try shows the service its slot uses, Outlook for a mailbox rather than Microsoft 365" do
    setup = Agent::RecipeSetup.new(users(:amy_acme), "unanswered_emails")

    logos = recipe_to_try_logos(setup).map { Nokogiri::HTML5.fragment(it).at_css("img")["src"] }

    assert_match %r{/integrations/outlook[-.]}, logos.first
    assert_match %r{/integrations/gmail[-.]}, logos.second
  end
end
