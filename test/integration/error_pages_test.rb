require "test_helper"

class ErrorPagesTest < ActionDispatch::IntegrationTest
  ERROR_PAGES = Rails.public_path.glob("{4,5}*.html").map { "/#{it.basename}" }

  test "static error pages keep their own copy and a way back, though rails app:update rewrites them" do
    ERROR_PAGES.each do |path|
      get path

      assert_select "html[lang=en]"
      assert_select "a[href='/']", "Back to Foreman"
    end
  end

  test "static error pages draw with the app's colours" do
    get "/error.css"
    light, dark = response.body.split("@media (prefers-color-scheme: dark)").map { it.scan(/--([\w-]+): ([^;]+);/).to_h }

    light.each { |token, value| assert_equal Palette[token, "light"], value, "--#{token}" }
    dark.each { |token, value| assert_equal Palette[token, "dark"], value, "--#{token} in dark mode" }

    ERROR_PAGES.each do |path|
      get path

      Palette::SCHEMES.each do |scheme|
        assert_select "meta[name=theme-color][media='(prefers-color-scheme: #{scheme})'][content=?]", Palette["background", scheme]
      end
    end
  end

  test "static error pages show the app's icon from a file beside them, since they're served when the app can't render" do
    ERROR_PAGES.each do |path|
      get path
      icons = css_select("link[rel=icon]").map { it["href"] }

      assert_equal %w[ /icon-32.png /icon.svg ], icons, path
      icons.each do |icon|
        get icon
        assert_response :success, icon
      end
    end
  end
end
