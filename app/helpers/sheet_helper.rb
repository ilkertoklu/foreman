module SheetHelper
  def place
    @place || "home"
  end

  def place_in(place)
    @place = place
  end

  def desk_tag(user, &)
    jump_panel = { controller: "jump-panel", action: "keydown.meta+k@window->jump-panel#search keydown.ctrl+k@window->jump-panel#search" }
    shortcuts = {
      controller: "shortcuts", action: "keydown@document->shortcuts#press:capture",
      shortcuts_jump_panel_outlet: ".desk", shortcuts_decisions_outlet: ".decisions", shortcuts_side_panel_outlet: ".side-panel", shortcuts_paths_value: keyboard_shortcut_paths
    }

    tag.div class: "desk", data: user.guest? ? jump_panel : jump_panel.merge(shortcuts) { |_, panel, keys| token_list(panel, keys) }, &
  end

  def crumbs(*pages)
    place_in place_of_parent(pages.first.last)
    content_for :crumbs, safe_join(pages.map { |name, path| link_to(name, path, class: "crumbs__sheet") })
  end

  private
    def place_of_parent(path)
      { decisions_path => "decisions", chats_path => "chats", agents_path => "agents", projects_path => "projects", profile_path => "settings" }.fetch(path)
    end
end
