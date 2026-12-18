require "application_system_test_case"

class CommandMenuTest < ApplicationSystemTestCase
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
  end

  test "a slash at the start of an empty message lists the bar's commands, filters them as you type, and leaves other slashes as text" do
    with_thinker do
      visit new_chat_path
      find(REPLY_BOX).send_keys("/")

      assert_selector "#composer_commands:popover-open #composer_command_list[role=listbox][aria-label=Commands]"
      assert_equal "composer_command_list_0", find(REPLY_BOX)["aria-activedescendant"]
      assert_equal "composer_command_list", find(REPLY_BOX)["aria-controls"]
      assert_selector "#composer_command_list_0[role=option][aria-selected=true]", text: "Attach files"
      assert_commands "Attach files", "What can Foreman do?", "Dictate", "New agent #{option_key} A", "Changes: Ask first", "Changes: Allow edits Current",
        "Model: Sample Model Current", "Model: Sample Thinker"
      assert_selector "#composer_commands [role=option][aria-keyshortcuts='Alt+A']", text: "New agent"
      assert_status "Attach files, 1 of 8."

      find(REPLY_BOX).send_keys("mod")
      assert_commands "Model: Sample Model Current", "Model: Sample Thinker", "Changes: Ask first", "Changes: Allow edits Current"

      find(REPLY_BOX).send_keys(:backspace, :backspace, :backspace, "changes first")
      assert_commands "Changes: Ask first"

      type_afresh("/xyz")
      assert_selector "#composer_commands:popover-open", text: "There’s no command by that name. Press Esc to keep what you typed as your message."
      assert_status "There’s no command by that name. Press Esc to keep what you typed as your message."
      find(REPLY_BOX).send_keys(:enter)
      assert_equal "/xyz", find(REPLY_BOX).value

      find(REPLY_BOX).send_keys(" bin")
      assert_no_selector "#composer_commands:popover-open"

      type_afresh("Budget /")
      assert_no_selector "#composer_commands:popover-open"
    end
  end

  test "arrow keys move through the commands and wrap around, Esc closes the list and keeps the text, and only an empty box opens it again" do
    visit new_chat_path
    find(REPLY_BOX).send_keys("/")
    count = command_count

    find(REPLY_BOX).send_keys(:down, :down)
    assert_selector "#composer_command_list_2[aria-selected=true]"
    assert_equal "composer_command_list_2", find(REPLY_BOX)["aria-activedescendant"]

    find(REPLY_BOX).send_keys(:up, :up, :up)
    assert_selector "#composer_command_list_#{count - 1}[aria-selected=true]"
    last = find("#composer_command_list_#{count - 1} .composer__command-label").text
    assert_status "#{last}, #{count} of #{count}."

    find(REPLY_BOX).send_keys(:escape)
    assert_no_selector "#composer_commands:popover-open"
    assert_selector "#{REPLY_BOX}:focus"
    assert_nil find(REPLY_BOX)["aria-activedescendant"]
    assert_equal "/", find(REPLY_BOX).value

    find(REPLY_BOX).send_keys("mod")
    assert_no_selector "#composer_commands:popover-open"

    find(REPLY_BOX).send_keys(:escape)
    assert_no_selector "#{REPLY_BOX}:focus"

    type_afresh("/")
    assert_selector "#composer_commands:popover-open"

    find(REPLY_BOX).send_keys(:tab)
    assert_no_selector "#composer_commands:popover-open"
  end

  test "Enter runs the chosen command on the bar without sending, and the chat starts with what the commands picked" do
    accounts(:acme).update!(web_search_enabled: true)

    with_thinker do
      visit new_chat_path

      assert_no_difference -> { Chat.count } do
        find(REPLY_BOX).send_keys("/model thi", :enter)
        assert_selector "#composer_models_trigger", text: "Sample Thinker"
        assert_equal "", find(REPLY_BOX).value
        assert_selector "#{REPLY_BOX}:focus"

        find(REPLY_BOX).send_keys("/web", :enter)
        assert_button "Turn off web search"

        find(REPLY_BOX).send_keys("/changes first", :enter)
        assert_selector "#composer_modes_trigger[aria-label='Changes: Ask first']"

        find(REPLY_BOX).send_keys("/web")
        assert_commands "Turn off web search On"
        type_afresh
      end

      find(REPLY_BOX).send_keys("Review the budget", :enter)
      assert_selector ".message--user", text: "Review the budget"

      chat = Chat.last
      assert_equal [ "fake-thinker", "ask", true ], [ chat.model_id, chat.permission_mode, chat.web_search ]
    end
  end

  test "a pointer picks a command, and New agent opens the new agent page, where it isn't offered again" do
    visit new_chat_path
    find(REPLY_BOX).send_keys("/agent")
    find("#composer_commands [role=option]", text: "New agent").click

    assert_current_path agents_recipes_path
    type_afresh("/")
    assert_selector "#composer_commands:popover-open"
    assert_no_selector "#composer_commands [role=option]", text: "New agent"
  end

  test "in a chat the commands move the chat to a project and start a request for an agent made from it" do
    amy = users(:amy_acme)
    chat = amy.chats.start("Summarize the quotes", model: ChatModel.default_for(amy)).tap { respond(it) }
    visit chat_path(chat)

    find(REPLY_BOX).send_keys("/")
    assert_commands "Attach files", "What can Foreman do?", "Dictate", "Move to a project", "Set up an agent from this chat", "Changes: Ask first",
      "Changes: Allow edits Current", "Model: Sample Model Current"

    find(REPLY_BOX).send_keys("agent", :enter)
    request = "Set up an agent that does the work in this chat: "
    assert_equal request, find(REPLY_BOX).value
    assert_equal [ request.length ] * 2, find(REPLY_BOX).evaluate_script("[ this.selectionStart, this.selectionEnd ]")

    type_afresh("/move", :enter)
    within("dialog#composer_move_chat[open]") do
      select "2026 budget", from: "Project"
      click_on "Move"
    end
    assert_eventually("The chat never moved to the project") { chat.reload.project == projects(:budget) }
  end

  test "where the window is short the list scrolls, and the highlighted command stays in view" do
    page.current_window.resize_to(1280, 520)
    visit new_chat_path
    find(REPLY_BOX).send_keys("/")
    assert_eventually("The list doesn't scroll") { find("#composer_commands").evaluate_script("this.scrollHeight > this.clientHeight") }

    find(REPLY_BOX).send_keys(:up)
    assert_selector "#composer_command_list_#{command_count - 1}[aria-selected=true]"
    assert_eventually("The highlighted command is out of view") { highlighted_command_in_view? }

    find(REPLY_BOX).send_keys(:down)
    assert_selector "#composer_command_list_0[aria-selected=true]"
    assert highlighted_command_in_view?
  ensure
    page.current_window.resize_to(1440, 900)
  end

  test "on a phone, moving the chat to a project opens a dialog the person can see" do
    page.current_window.resize_to(390, 844)
    amy = users(:amy_acme)
    chat = amy.chats.start("Summarize the quotes", model: ChatModel.default_for(amy)).tap { respond(it) }
    visit chat_path(chat)

    find(REPLY_BOX).send_keys("/move", :enter)
    assert_selector "dialog#composer_move_chat[open]", visible: :visible
  ensure
    page.current_window.resize_to(1440, 900)
  end

  test "on an empty Decisions a slash in the box opens the commands, not the single-key search" do
    visit decisions_path
    assert_text "Nothing is waiting for you"

    find(REPLY_BOX).send_keys("/")
    assert_selector "#composer_commands:popover-open"
    assert_selector "#composer_commands [role=option]", text: "New agent"
    assert_no_selector "input[type=search]:focus"

    find(REPLY_BOX).send_keys(:escape)
    assert_selector "#{REPLY_BOX}:focus"
  end

  test "on a phone the list spans the reply box" do
    page.current_window.resize_to(390, 844)
    visit new_chat_path
    find(REPLY_BOX).send_keys("/")

    assert_eventually("The list doesn't span the reply box") { width_of(".composer__box") == width_of("#composer_commands") }
  ensure
    page.current_window.resize_to(1440, 900)
  end

  private
    def type_afresh(*keys)
      box = find(REPLY_BOX)
      box.execute_script("this.focus(); this.setSelectionRange(this.value.length, this.value.length)")
      box.send_keys(*Array.new(box.value.length, :backspace), *keys)
    end

    def width_of(selector)
      find(selector).evaluate_script("Math.round(this.getBoundingClientRect().width)")
    end

    def command_count
      all("#composer_commands [role=option]").size
    end

    def assert_commands(*expected)
      assert_equal expected, all("#composer_commands [role=option]", count: expected.size).map { it.text.squish }
    end

    def option_key
      page.evaluate_script("navigator.userAgent").match?(KeyboardShortcutsHelper::APPLE_DEVICES) ? "⌥" : "Alt"
    end

    def highlighted_command_in_view?
      find("#composer_commands").evaluate_script(<<~JS)
        (({ top, bottom }, item) => item.top >= top && item.bottom <= bottom)(this.getBoundingClientRect(), this.querySelector("[aria-selected=true]").getBoundingClientRect())
      JS
    end

    def assert_status(text)
      assert_selector "[data-command-menu-target=status][role=status]", text: text, visible: :all
    end
end
