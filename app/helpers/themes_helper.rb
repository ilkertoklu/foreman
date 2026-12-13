module ThemesHelper
  THEMES = { nil => "System", "light" => "Light", "dark" => "Dark" }.freeze

  def theme
    cookies[:theme].presence_in(Palette::SCHEMES)
  end

  def theme_choices
    THEMES
  end

  def theme_color_tags
    if theme
      tag.meta name: "theme-color", content: Palette.background(place, theme)
    else
      safe_join Palette::SCHEMES.map { tag.meta(name: "theme-color", content: Palette.background(place, it), media: "(prefers-color-scheme: #{it})") }
    end
  end

  def dark_ground_media
    { "dark" => "all", "light" => "not all" }.fetch(theme, "(prefers-color-scheme: dark)")
  end
end
