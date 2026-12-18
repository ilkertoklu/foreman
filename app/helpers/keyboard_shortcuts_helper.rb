module KeyboardShortcutsHelper
  MODIFIERS_ELSEWHERE = { "⌘" => "Ctrl", "⌥" => "Alt", "⇧" => "Shift" }.freeze
  APPLE_DEVICES = /Mac|iPhone|iPad/

  def keyboard_shortcut_paths
    { decisions: decisions_path, chats: chats_path, agents: agents_path, projects: projects_path, settings: profile_path,
      new_chat: new_chat_path, new_agent: agents_recipes_path }
  end

  def shortcut_keys(*alternatives)
    safe_join(alternatives.compact.map { shortcut_combination(it) }, tag.span("or", class: "shortcuts__or"))
  end

  def shortcut_pair(forward, back)
    safe_join([ shortcut_combination(forward), shortcut_combination(back) ], tag.span(",", class: "shortcuts__comma"))
  end

  def shortcut_key(key)
    tag.kbd key_name(key), class: "kbd"
  end

  def shortcut_title(label, keys)
    "#{label} (#{shortcut_text(keys)})"
  end

  def shortcut_text(keys)
    Array(keys).map { key_name(it) }.join(" ")
  end

  private
    def key_name(key)
      apple_keyboard? ? key : MODIFIERS_ELSEWHERE.fetch(key, key)
    end

    def shortcut_combination(keys)
      safe_join(Array(keys).map { shortcut_key(it) })
    end

    def apple_keyboard?
      request.user_agent.to_s.match?(APPLE_DEVICES)
    end
end
