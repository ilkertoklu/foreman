require "test_helper"

class PagesHelperTest < ActionView::TestCase
  include ConnectionsHelper, IconsHelper

  test "the trail visits each tool in turn and ends at the decisions" do
    trail = Nokogiri::HTML5.fragment(trail_tag(Agent::Recipe::CATEGORIES.fetch("finance").integrations)).at("svg")

    assert_equal 3, trail.css("image").size
    assert_equal 4, trail.css("circle").size
    assert_equal "home-trail__stop home-trail__stop--last", trail.css("circle").last["class"]
  end

  test "the trail holds from one tool to the most an area uses" do
    Agent::Recipe.categories.each do |category|
      tools = category.integrations
      trail = Nokogiri::HTML5.fragment(trail_tag(tools)).at("svg")

      assert_equal tools.size + 1, trail.css("circle").size, category.key
    end
  end

  test "a tool without a logo of its own is drawn as a plug" do
    trail = Nokogiri::HTML5.fragment(trail_tag([ Integration.find("custom") ])).at("svg")

    assert_empty trail.css("image")
    assert_equal 1, trail.css("g.home-trail__plug").size
  end
end
