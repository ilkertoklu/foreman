require "test_helper"

class ConnectionsHelperTest < ActionView::TestCase
  include IconsHelper

  test "every brand has its own logo file, and the brands that ask for it a dark-ground one too" do
    logos = ConnectionsHelper::BRANDS.map { "integrations/#{it.to_s.dasherize}.svg" } +
      ConnectionsHelper::BRANDS_WITH_A_LOGO_FOR_DARK_GROUNDS.map { "integrations/#{it.to_s.dasherize}-on-dark.svg" }

    logos.each { assert Rails.application.assets.load_path.find(it), "#{it} is missing" }
  end

  test "a logo is an image beside the service's name, so it says nothing to a screen reader" do
    render inline: "<%= brand_logo(:gmail) %>"

    assert_select ".integration-logo img[alt=''][src*='integrations/gmail']"
    assert_select "source", count: 0
  end

  test "on a dark ground a brand that gives a light logo for it switches to that logo" do
    render inline: "<%= brand_logo(:github) %>"

    assert_select "picture source[media='(prefers-color-scheme: dark)'][srcset*='integrations/github-on-dark']"
    assert_select "picture img[src*='integrations/github']"
  end

  test "Microsoft 365 shows its own app mark, each of its services its own, and a server without a logo a plug" do
    render inline: <<~ERB
      <%= integration_logo(Integration.find(:microsoft)) %>
      <%= integration_logo(Integration.find(:microsoft), service: "Teams") %>
      <%= integration_logo(Integration.find(:atlassian), service: "Jira") %>
      <%= integration_logo(Integration.find(:custom)) %>
    ERB

    assert_select "img[src*='integrations/microsoft-365']"
    assert_select "img[src*='integrations/teams']"
    assert_select "img[src*='integrations/atlassian']"
    assert_select ".integration-logo > svg[aria-hidden]"
  end
end
