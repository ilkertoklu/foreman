require "test_helper"

class LandingsControllerTest < ActionDispatch::IntegrationTest
  test "visitors see the public site, with ways to sign in and none into an app" do
    get landing_path

    assert_response :success
    assert_select "a[href=?]", new_session_path, minimum: 1
    assert_select "a[href=?]", session_menu_path, count: 0
  end

  test "every link within the page leads to a section on it" do
    get landing_path

    targets = css_select("a[href^='#']").map { it["href"].delete_prefix("#") }
    assert_not_empty targets
    assert_empty targets - css_select("[id]").map { it["id"] }
  end

  test "every recipe is offered once under its area, each leading to signing up with it" do
    get landing_path

    assert_select "input[type=radio][name=home_area]", Agent::Recipe.categories.size
    Agent::Recipe.categories.each do |category|
      assert_select "[aria-labelledby=category_#{category.key}] a[href^=?]", new_signup_path, category.recipes.size
    end
    Agent::Recipe.all.each do |recipe|
      assert_select "a[href=?]", new_signup_path(recipe: recipe.key), 1
    end
  end

  test "every ready app is named" do
    get landing_path

    assert_select "#connections li", ApplicationController.helpers.ready_apps.size
  end

  test "every plan can be picked, each with its price and a way to start" do
    get landing_path

    assert_select "input[type=radio][name=home_plan]", Plan.all.size
    Plan.all.each do |plan|
      assert_select "label:has(input[value=?])", plan.key, text: /#{Regexp.escape(ApplicationController.helpers.dollars(plan.price_cents_per_seat))}/
    end
    assert_select "#pricing a[href=?]", new_session_path, Plan.all.size
  end

  test "the trial is offered beside the way in only to those who can still take it, while the price list tells everyone about it" do
    get landing_path
    offered = trial_mentions
    assert_operator offered, :>, 1

    identities(:amy).update!(trial_claimed_at: 1.month.ago)
    sign_in_as identities(:amy)
    get landing_path
    assert_equal 1, trial_mentions

    sign_in_as Identity.create!(email_address: "sam@new.example")
    get landing_path
    assert_equal offered, trial_mentions
  end

  test "without billing, the front page names no prices, plans, credits or trial, and every link still leads somewhere on it" do
    without_billing { get landing_path }

    assert_select "#pricing", count: 0
    assert_select "a[href='#pricing']", count: 0
    assert_select "a[href=?]", new_session_path, text: "Get started", minimum: 1
    assert_select "a", text: /free/i, count: 0
    assert_select ".home-intro__words, #faq, .home-footer, section[aria-labelledby=closing_title]", text: /\b(prices?|plans?|credits?|trial|cancel|free)\b|card needed/i, count: 0
    assert_select "#faq summary", text: /Which models are there/

    targets = css_select("a[href^='#']").map { it["href"].delete_prefix("#") }
    assert_empty targets - css_select("[id]").map { it["id"] }
  end

  test "signed in people are greeted by name and led into their decisions or the app, never to signing in" do
    sign_in_as identities(:amy)

    get landing_path
    assert_response :success
    assert_select "header", text: /#{users(:amy_acme).first_name}/
    assert_select "header a[href=?]", decisions_path(script_name: accounts(:acme).slug), 1
    assert_select "a[href=?]", root_path(script_name: accounts(:acme).slug), minimum: 1
    assert_select "a[href=?]", new_session_path, count: 0
  end

  test "someone in several accounts goes back into the one they used last, or chooses when it isn't known" do
    users(:amy_acme).dup.tap { it.account = accounts(:globex) }.save!
    sign_in_as identities(:amy)

    get "/"
    assert_select "header a[href=?]", session_menu_path

    get root_url(script_name: accounts(:globex).slug)
    get "/"
    assert_select "header a[href=?]", decisions_path(script_name: accounts(:globex).slug)

    get root_url(script_name: accounts(:acme).slug)
    get "/"
    assert_select "header a[href=?]", decisions_path(script_name: accounts(:acme).slug)
  end

  test "an account someone has left isn't where the way in leads" do
    users(:amy_acme).dup.tap { it.account = accounts(:globex) }.save!
    sign_in_as identities(:amy)
    get root_url(script_name: accounts(:globex).slug)

    User.find_by(identity: identities(:amy), account: accounts(:globex)).update!(deactivated_at: Time.current)

    get "/"
    assert_select "header a[href=?]", decisions_path(script_name: accounts(:acme).slug)
  end

  test "a guest's way in is the chats shown to them" do
    sign_in_as identities(:customer)

    get landing_path
    assert_select "header a[href=?]", root_path(script_name: accounts(:acme).slug)
    assert_select "a[href=?]", decisions_path(script_name: accounts(:acme).slug), count: 0
  end

  test "the signed in and signed out pages are never kept for one another" do
    get landing_path
    signed_out = response.headers["ETag"]
    assert_match "private", response.headers["Cache-Control"]
    assert_select "meta[name=turbo-cache-control][content=no-preview]"

    sign_in_as identities(:amy)
    get landing_path, headers: { "If-None-Match" => signed_out }
    assert_response :success
    assert_match "private", response.headers["Cache-Control"]
    assert_not_equal signed_out, response.headers["ETag"]
    assert_select "header a[href=?]", decisions_path(script_name: accounts(:acme).slug)
  end

  test "the public site is drawn without a query" do
    assert_no_queries { get landing_path }
    assert_response :success
  end

  test "a shared link carries the page's title, description and picture" do
    get landing_path

    assert_select "link[rel=canonical][href=?]", landing_url
    assert_select "meta[property='og:url'][content=?]", landing_url
    assert_select "meta[property='og:title'][content=?]", css_select("title").text
    assert_select "meta[property='og:description'][content=?]", css_select("meta[name=description]").first["content"]
    assert_select "meta[property='og:image'][content=?]", "#{landing_url}icon.png"
    assert_select "meta[name='twitter:card'][content=summary]"
  end

  test "the root inside an account is still the app" do
    sign_in_as identities(:amy)

    get root_url(script_name: accounts(:acme).slug)
    assert_response :success
    assert_select "#jump_panel"
    assert_select "link[rel=canonical]", count: 0
  end

  private
    def trial_mentions
      trial = Nokogiri::HTML5.fragment(ApplicationController.render(partial: "pages/home/trial")).text.squish
      css_select("p").count { it.text.squish.include?(trial) }
    end
end
