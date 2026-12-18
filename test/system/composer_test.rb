require "application_system_test_case"

class ComposerTest < ApplicationSystemTestCase
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
  end

  test "a chosen file can be taken off before sending" do
    visit new_chat_path
    find(".composer input[type=file][multiple]", visible: :all)
      .attach_file([ file_fixture("invoice.pdf"), file_fixture("refund.pdf") ].map(&:to_s))

    within(".composer__files") do
      assert_selector ".file-chip", count: 2
      find("button[aria-label='Remove invoice.pdf']").click
      assert_selector ".file-chip", count: 1, text: "refund.pdf"
    end
  end

  test "the plus menu turns web search on, and the Web button beside it turns it off again" do
    accounts(:acme).update!(web_search_enabled: true)
    visit new_chat_path
    assert_no_button "Turn off web search"

    click_on "Attach files and more options"
    within("#composer_more") do
      assert_button "Attach files"
      find("label.composer__web", text: "Search the web").click
    end
    send_keys :escape

    click_on "Turn off web search"
    assert_no_button "Turn off web search"
    assert_not find("#chat_web_search", visible: :all).checked?
  end

  test "a scanned page joins the files like an attached one" do
    visit new_chat_path
    find("input[type=file][capture=environment]", visible: :all).attach_file(file_fixture("logo.png").to_s)

    assert_selector ".composer__files .file-chip", text: "logo.png"
    assert_equal [ "logo.png" ], find(".composer input[type=file][multiple]", visible: :all).evaluate_script("[ ...this.files ].map(file => file.name)")
  end

  test "before the first message the plus menu picks the project and the bar picks the approval mode, model and effort, and the chat starts with them" do
    with_thinker do
      visit new_chat_path

      click_on "Attach files and more options"
      within("#composer_more") do
        click_on "Project"
        find("label", text: "2026 budget").click
        assert_selector "[data-composer-menu-value=project_id]", text: "2026 budget"
        assert_no_selector "#composer_projects", visible: :visible
      end
      send_keys :escape

      click_on "Changes: Allow edits"
      within("#composer_modes") { find("label", text: "Ask first").click }
      assert_no_selector "#composer_modes", visible: :visible
      assert_selector "#composer_modes_trigger[aria-label='Changes: Ask first']", text: "Ask first"

      find("#composer_models_trigger").click
      within("#composer_models") do
        assert_no_text "Thinking level"
        click_on "More models"
        assert_text "Use credits faster"
        find("label", text: "Sample Thinker").click
      end
      assert_selector "#composer_models_trigger", text: "Sample Thinker"

      find("#composer_models_trigger").click
      within("#composer_models") do
        click_on "Thinking level"
        assert_selector "#composer_efforts[aria-label='Thinking level']"
        assert_no_text "Effort"
        assert_equal [ "Automatic", "Low", "Medium", "High" ], all("#composer_efforts label", count: 4).map { it.text.split.first }
        find("label", text: "High").click
      end
      assert_selector "#composer_models_trigger[aria-label='Model: Sample Thinker, thinking level: High']", text: /Sample Thinker\s+High/

      find(REPLY_BOX).send_keys("Review the budget", :enter)
      assert_selector ".message--user", text: "Review the budget"

      chat = Chat.last
      assert_equal [ "fake-thinker", "high", "ask", projects(:budget) ], [ chat.model_id, chat.thinking_effort, chat.permission_mode, chat.project ]
    end
  end

  test "the model picker works from the keyboard, and Enter picks a model without sending" do
    with_thinker do
      visit new_chat_path
      find(REPLY_BOX).send_keys("Don’t send yet")

      find("#composer_models_trigger").send_keys(:enter)
      assert_selector "#composer_models input[value='fake:fake-model']:focus", visible: :all
      send_keys :down, :enter
      assert_selector "#composer_costlier_models label", text: "Sample Thinker"

      send_keys :down, :enter
      assert_selector "#composer_models_trigger", text: "Sample Thinker"
      assert_selector "#composer_models_trigger:focus"
      assert_equal "Don’t send yet", find(REPLY_BOX).value
      assert_no_selector ".message--user"
    end
  end

  test "an empty Decisions starts a chat with the same bar: project, approval mode and model chosen before the first message" do
    visit decisions_path
    assert_text "Nothing is waiting for you"
    assert_no_selector "#{REPLY_BOX}:focus"

    click_on "Attach files and more options"
    within("#composer_more") do
      click_on "Project"
      find("label", text: "2026 budget").click
    end
    send_keys :escape
    click_on "Changes: Allow edits"
    within("#composer_modes") { find("label", text: "Ask first").click }
    find("#composer_models_trigger").click
    assert_selector "#composer_models:popover-open label", text: "Sample Model"
    send_keys :escape

    find(REPLY_BOX).send_keys("Review the budget", :enter)
    assert_selector ".message--user", text: "Review the budget"
    assert_equal [ "ask", projects(:budget) ], [ Chat.last.permission_mode, Chat.last.project ]
  end

  test "the plus menu's integrations open the services dialog" do
    visit new_chat_path

    click_on "Attach files and more options"
    within("#composer_more") { click_on "Connections" }
    assert_selector "dialog[open] h2", text: "Connect a tool"
  end

  test "in a chat the plus menu has only what a reply takes, and the approval mode changes the chat at once" do
    amy = users(:amy_acme)
    chat = amy.chats.start("Summarize the quotes", model: ChatModel.default_for(amy), permission_mode: "ask").tap { respond(it) }
    visit chat_path(chat)

    click_on "Attach files and more options"
    assert_equal [ "Attach files", "What can Foreman do? Agents, your tools and more" ], all("#composer_more > .menu__item", count: 2).map { it.text.squish }
    send_keys :escape

    click_on "Changes: Ask first"
    within("#composer_modes") { find("label", text: "Allow edits").click }
    assert_selector "##{ActionView::RecordIdentifier.dom_id(chat, :permissions_trigger)}[aria-label='Changes: Allow edits']"
    assert_eventually("The chat never took edits without asking") { chat.reload.allows_edits? }
  end

  test "in a chat the arrow keys move through the approval modes without picking one, and Enter picks and keeps the focus on the bar" do
    amy = users(:amy_acme)
    chat = amy.chats.start("Summarize the quotes", model: ChatModel.default_for(amy), permission_mode: "ask").tap { respond(it) }
    visit chat_path(chat)
    trigger = "##{ActionView::RecordIdentifier.dom_id(chat, :permissions_trigger)}"

    find(trigger).send_keys(:enter)
    assert_selector "#composer_modes input[value=ask]:focus", visible: :all
    send_keys :right, :left
    assert_selector "#composer_modes input[value=ask]:checked:focus", visible: :all

    send_keys :down, :enter
    assert_selector "#{trigger}[aria-label='Changes: Allow edits']:focus"
    assert_eventually("The chat never took edits without asking") { chat.reload.allows_edits? }
  end

  test "where allowing everything is off, the owner reaches its setting from the approval modes by keyboard" do
    visit new_chat_path

    find("#composer_modes_trigger").send_keys(:enter)
    assert_selector "#composer_modes input[value=edits]:focus", visible: :all
    send_keys :down
    assert_selector "#composer_modes a:focus", text: "assistant settings"

    send_keys :enter
    assert_current_path profile_assistant_path
    assert_selector "#permission_limit select option[selected]", text: "Allow edits"
  end

  test "on a phone the model shows only its maker's logo and the menus rise from the bottom" do
    page.current_window.resize_to(390, 844)
    visit new_chat_path

    assert_no_selector "#composer_models_trigger .model-picker__name", visible: :visible
    assert_selector "#composer_models_trigger .model-logo", visible: :visible

    click_on "Attach files and more options"
    assert_eventually("The menu doesn't rise from the bottom") do
      find("#composer_more").evaluate_script("(({ left, right, bottom }) => left === 0 && Math.round(right) === innerWidth && Math.round(bottom) === innerHeight)(this.getBoundingClientRect())")
    end
  ensure
    page.current_window.resize_to(1440, 900)
  end

  test "where the bar has no room, the plus menu takes the model and the approval mode and opens them" do
    page.current_window.resize_to(320, 700)
    visit new_chat_path
    assert_no_selector "#composer_models_trigger", visible: :visible
    assert_no_selector "#composer_modes_trigger", visible: :visible

    click_on "Attach files and more options"
    within("#composer_more") { find(".menu__item", text: "Model Sample Model", normalize_ws: true).click }
    assert_selector "#composer_models:popover-open label", text: "Sample Model"
    send_keys :escape
    assert_selector "#composer_more .menu__item:focus", text: "Model Sample Model", normalize_ws: true

    find(".menu__item", text: "Model Sample Model", normalize_ws: true).click
    find("#composer_models label", text: "Sample Model").click
    assert_no_selector "#composer_more", visible: :visible

    click_on "Attach files and more options"
    within("#composer_more") { find(".menu__item", text: "Changes Allow edits", normalize_ws: true).click }
    within("#composer_modes") { find("label", text: "Ask first").click }
    assert_no_selector "#composer_more", visible: :visible

    click_on "Attach files and more options"
    assert_selector "#composer_more .menu__item", text: "Changes Ask first", normalize_ws: true
  ensure
    page.current_window.resize_to(1440, 900)
  end

  test "the mic's tooltip says what pressing it does, while it listens too" do
    page.driver.browser.evaluate_on_new_document <<~JS
      window.SpeechRecognition = class { start() {} stop() { this.onend() } abort() {} }
    JS
    visit new_chat_path

    find(".composer__mic[title=Dictate][aria-pressed=false]").click
    assert_selector ".composer__mic[title='Stop dictating'][aria-pressed=true]"

    find(".composer__mic").click
    assert_selector ".composer__mic[title=Dictate][aria-pressed=false]"
  end

  test "asking for an agent writes the request into the box, and pressing again takes it back" do
    visit new_chat_path(welcome: true)

    click_on "Write what you need, and I’ll set up the agent"
    assert_selector "button.welcome__write[aria-pressed=true]"
    assert_equal ChatsHelper::AGENT_REQUEST, find(REPLY_BOX).value
    find(REPLY_BOX).send_keys("list the open invoices every Monday")

    click_on "Write what you need, and I’ll set up the agent"
    assert_selector "button.welcome__write[aria-pressed=false]"
    assert_equal "list the open invoices every Monday", find(REPLY_BOX).value

    click_on "Summarize a file"
    assert_equal "Summarize the file I attached, then list what I need to do.", find(REPLY_BOX).value
  end

  test "the reply box takes the cursor on arrival and after a send, and never takes it back from where the person moved it" do
    amy = users(:amy_acme)
    chat = amy.chats.start("Summarize the quotes", model: ChatModel.default_for(amy)).tap { respond(it) }

    visit chat_path(chat)
    assert_selector "#{REPLY_BOX}:focus"

    move_the_cursor_away_while_a_broadcast_lands
    assert_no_selector "#{REPLY_BOX}:focus"

    open_jump_panel_menu_of "Summarize the quotes"
    click_on "Pin"
    assert_text "Pinned the chat."
    assert_no_selector "#{REPLY_BOX}:focus"
    page.send_keys :escape
    assert_no_selector "#jump_panel:popover-open"
    assert_no_selector "#{REPLY_BOX}:focus"

    find(REPLY_BOX).send_keys("Which one is the biggest?", :enter)
    assert_selector ".message--user", text: "Which one is the biggest?"
    assert_selector "#{REPLY_BOX}:focus"
  end

  test "a reply begun in a chat, with its files, stays through the person's own change that reloads the chat" do
    amy = users(:amy_acme)
    chat = amy.chats.start("Summarize the quotes", model: ChatModel.default_for(amy)).tap { respond(it) }

    visit chat_path(chat)
    find(REPLY_BOX).fill_in with: "Which one is the biggest?"
    find(".composer input[type=file][multiple]", visible: :all).attach_file(file_fixture("invoice.pdf").to_s)

    open_jump_panel_menu_of "Summarize the quotes"
    click_on "Pin"
    assert_text "Pinned the chat."

    assert_field with: "Which one is the biggest?"
    assert_selector ".composer__files .file-chip", text: "invoice.pdf"
  end

  test "a message begun on Home stays while the person's own change from the jump panel lands on the page" do
    amy = users(:amy_acme)
    amy.chats.start("Summarize the quotes", model: ChatModel.default_for(amy)).tap { respond(it) }

    visit new_chat_path
    find(REPLY_BOX).fill_in with: "Plan the offsite"

    open_jump_panel_menu_of "Summarize the quotes"
    click_on "Pin"
    assert_text "Pinned the chat."
    open_jump_panel
    within("nav[aria-labelledby=jump_panel_pinned]") { assert_link "Summarize the quotes" }

    assert_field with: "Plan the offsite"
  end

  test "a sent reply leaves the box with its files at once, and what the person writes while it goes out stays" do
    amy = users(:amy_acme)
    chat = amy.chats.start("Summarize the quotes", model: ChatModel.default_for(amy)).tap { respond(it) }

    visit chat_path(chat)
    find(".composer input[type=file][multiple]", visible: :all).attach_file(file_fixture("invoice.pdf").to_s)
    while_the_reply_is_slow_to_go_out(answered_on: dom_id(chat, :queue)) do
      find(REPLY_BOX).send_keys("Which one is the biggest?", :enter)

      assert_field with: "", focused: true
      assert_no_selector ".composer__files .file-chip"
      find(REPLY_BOX).send_keys("And the smallest?")
    end

    assert_selector ".message--user", text: "Which one is the biggest?"
    assert_equal "And the smallest?", find(REPLY_BOX).value
  end

  test "the caret waits after the words the box opens with, whether the box takes the cursor on arrival or the person tabs in" do
    visit agents_recipes_path
    assert_selector "#{REPLY_BOX}:focus"
    assert_caret_after_the_agent_request

    page.current_window.resize_to 1440, 240
    visit agents_recipes_path
    assert_no_selector "#{REPLY_BOX}:focus"

    find(".composer__bar button", match: :first).send_keys([ :shift, :tab ])
    assert_selector "#{REPLY_BOX}:focus"
    assert_caret_after_the_agent_request
  end

  private
    def while_the_reply_is_slow_to_go_out(answered_on:)
      page.execute_script <<~JS, answered_on
        const [ answer ] = arguments
        const sent = new Promise(send => window.letTheReplyGo = send)
        const fetchNow = window.fetch
        window.fetch = (url, options) => options?.method?.toUpperCase() === "POST" ? sent.then(() => fetchNow(url, options)) : fetchNow(url, options)
        window.replyAnswered = new Promise(answered => addEventListener("turbo:before-stream-render", (event) => {
          if (event.target.target !== answer) return
          const render = event.detail.render
          event.detail.render = async (stream) => { await render(stream); answered() }
        }))
      JS
      yield
      page.evaluate_async_script "letTheReplyGo(); replyAnswered.then(arguments[0])"
    end

    def assert_caret_after_the_agent_request
      assert_equal ChatsHelper::AGENT_REQUEST, find(REPLY_BOX).value
      assert_equal [ ChatsHelper::AGENT_REQUEST.length ] * 2, find(REPLY_BOX).evaluate_script("[ this.selectionStart, this.selectionEnd ]")
    end
end
