require "test_helper"

class PaletteTest < ActiveSupport::TestCase
  test "a token reads its light or dark side, following the tokens it names" do
    assert_equal "#f5faf6", Palette["background", "light"]
    assert_equal "#0b151b", Palette["background", "dark"]
    assert_equal "rgb(0 0 0 / 0.04)", Palette["sheet-shade", "dark"]
  end

  test "a translucent token is flattened onto the ground it sits on" do
    assert_equal "#e5e6e7", Palette.solid("border", "light", on: "card")
    assert_equal "#252e34", Palette.solid("border", "dark", on: "background")
  end

  test "a place's background is the paper the stylesheet gives it, and a page with no place keeps the desk's" do
    assert_equal "#fff9f5", Palette.background("decisions", "light")
    assert_equal "#f5f9ff", Palette.background("chats", "light")
    assert_equal "#fcf7ff", Palette.background("agents", "light")
    assert_equal "#0b151b", Palette.background("decisions", "dark")
    assert_equal Palette["background", "light"], Palette.background("home", "light")
  end
end
