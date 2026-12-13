require "test_helper"

class Profiles::ThemesControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:mike)
  end

  test "the page follows the device until the person picks a theme on their profile, in this browser" do
    get edit_profile_path
    assert_select "html:not([data-theme])"
    assert_select "meta[name=theme-color][media]", 2
    assert_select "section#appearance form[action=?] button[aria-pressed=true]", profile_theme_path, text: "System"

    patch profile_theme_path, params: { theme: "dark" }
    assert_redirected_to edit_profile_path(anchor: "appearance")
    follow_redirect!

    assert_select "html[data-theme=dark]"
    assert_select "meta[name=theme-color]:not([media])[content=?]", "#0b151b"
    assert_select "section#appearance button[aria-pressed=true]", text: "Dark"
  end

  test "the browser's bar takes the paper of the page's place, for both of the device's schemes or for the theme picked" do
    get decisions_path
    assert_select "meta[name=theme-color][media='(prefers-color-scheme: light)'][content=?]", "#fff9f5"
    assert_select "meta[name=theme-color][media='(prefers-color-scheme: dark)'][content=?]", "#0b151b"

    patch profile_theme_path, params: { theme: "light" }
    get agents_path
    assert_select "meta[name=theme-color]", 1
    assert_select "meta[name=theme-color]:not([media])[content=?]", "#fcf7ff"
  end

  test "going back to the system's choice forgets the theme, and so does a theme nobody offers" do
    patch profile_theme_path, params: { theme: "light" }
    assert_equal "light", cookies[:theme]

    patch profile_theme_path, params: { theme: "sepia" }
    assert cookies[:theme].blank?

    get edit_profile_path
    assert_select "html:not([data-theme])"
  end

  test "a guest picks the theme of their browser on their own profile" do
    sign_in_as users(:customer_acme).identity

    get profile_path
    assert_select "section#appearance form[action=?] button[aria-pressed=true]", profile_theme_path, text: "System"

    patch profile_theme_path, params: { theme: "dark" }
    assert_redirected_to profile_path(anchor: "appearance")
    follow_redirect!
    assert_select "html[data-theme=dark]"
    assert_select "section#appearance button[aria-pressed=true]", text: "Dark"

    patch profile_theme_path(format: :json), params: { theme: "light" }
    assert_response :not_found
  end
end
