require "test_helper"

class KeyboardShortcutsHelperTest < ActionView::TestCase
  test "a shortcut's tooltip names the keys the way the person's keyboard does" do
    request.user_agent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)"
    assert_equal "Search or jump to (⌘ K)", shortcut_title("Search or jump to", %w[ ⌘ K ])

    request.user_agent = "Mozilla/5.0 (Windows NT 10.0; Win64; x64)"
    assert_equal "Search or jump to (Ctrl K)", shortcut_title("Search or jump to", %w[ ⌘ K ])
    assert_equal "Send (Enter)", shortcut_title("Send", "Enter")
  end
end
