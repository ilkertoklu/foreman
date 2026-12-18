require "application_system_test_case"

class DecisionsTest < ApplicationSystemTestCase
  setup do
    within_account accounts(:globex)
    @dana = users(:dana_globex)
    @chat, @tool_call = chats(:ticket_request), ruby_llm_tool_calls(:ticket_request)
    sign_in_as identities(:dana)
  end

  test "Enter on the chosen card approves it" do
    visit decisions_path
    find(".decision").send_keys(:enter)

    assert_selector ".decision-row", count: 2
    assert_equal "approved", @tool_call.reload.approval
  end

  test "A approves the card instead of starting an agent, and D denies the next with the reason written on it" do
    following = ruby_llm_tool_calls(:support_tickets_run)

    visit decisions_path
    find("body").send_keys("a")
    assert_selector ".decision-row", count: 2
    assert_equal "approved", @tool_call.reload.approval

    find(".approval__reason summary").click
    find(".approval__reason textarea").send_keys("Let’s talk it over with the team first.", :escape)
    find("body").send_keys("d")

    assert_selector ".decision-row", count: 1
    assert_equal [ "denied", "Let’s talk it over with the team first." ], [ following.reload.approval, Decision.new(following).denial_reason ]
  end

  test "Shift+A approves the change and allows it for the rest of the chat" do
    visit decisions_path
    find("body").send_keys([ :shift, "a" ])

    assert_selector ".decision-row", count: 2
    assert_equal "approved", @tool_call.reload.approval
    assert_equal [ "fake_tools_create_ticket" ], @chat.reload.allowed_tool_names
  end

  test "W opens why the change is asked, a refresh keeps it open, and W closes it" do
    visit decisions_path
    find("body").send_keys("w")

    assert_selector ".decision__why[open] summary:focus"
    assert_text "This chat is set to “Ask first”"

    stub_replies tool_call(:fake_tools_create_ticket, title: "Open one more ticket", body: "Note"), "OK."
    respond agents(:weekly_report).run_later
    deliver Turbo::StreamsChannel.turbo_stream_refresh_tag
    assert_selector ".decision-row", count: 4
    assert_selector ".decision__why[open]"

    page.send_keys("w")
    assert_no_selector ".decision__why[open]"
    assert_no_text "This chat is set to “Ask first”"
  end

  test "a card's technical details or an agent's instructions opened on Decisions stay open through a refresh" do
    stub_replies tool_call(:propose_agent, name: "Invoice reminder", instructions: "List the overdue invoices.", trigger: "manual"), "OK."
    proposal = @dana.chats.start("Remind me about overdue invoices", model: ChatModel.default_for(@dana)).tap { respond(it) }.undecided_tool_calls.sole

    visit decisions_path(selected: @tool_call.id)
    assert_no_selector ".approval__raw[open]"
    find(".approval__raw summary", text: "Technical details").click
    another_decision_arrives
    assert_selector ".approval__raw[open]"

    visit decisions_path(selected: proposal.id)
    find(".approval__more summary", text: "Instructions").click
    another_decision_arrives
    assert_selector ".approval__more[open]", text: "List the overdue invoices."
  end

  test "E takes the cursor to the end of a draft's text, and the approval sends it as edited, even after a refresh" do
    fake_tools.tool("send_message", "Sends an email.", { to: :string, body: :string }, title: "Send email") { "Sent." }
    stub_replies tool_call(:fake_tools_send_message, to: "mark@example.com", body: "Hi Mark"), "OK."
    draft = @dana.chats.start("Write to Mark", model: ChatModel.default_for(@dana), permission_mode: "ask").tap { respond(it) }.undecided_tool_calls.sole

    visit decisions_path(selected: draft.id)
    find("body").send_keys("e")
    assert_selector ".approval__editor:focus"
    page.send_keys(", the decisions are attached.")

    stub_replies tool_call(:fake_tools_create_ticket, title: "Open one more ticket", body: "Note"), "OK."
    respond agents(:weekly_report).run_later
    deliver Turbo::StreamsChannel.turbo_stream_refresh_tag
    assert_selector ".decision-row", count: 5
    assert_equal "Hi Mark, the decisions are attached.", find(".approval__editor").value

    click_on "Approve"
    assert_selector ".decision-row", count: 4
    assert_equal [ "approved", "Hi Mark, the decisions are attached." ], [ draft.reload.approval, Decision.new(draft).edited_arguments["body"] ]
  end

  test "a reason written on Decisions stays through a refresh, also with its box folded away" do
    visit decisions_path
    find(".approval__reason summary").click
    find(".approval__reason textarea").send_keys("Let’s talk it over with the team first.")
    find(".approval__reason summary").click
    assert_no_selector ".approval__reason[open]"

    stub_replies tool_call(:fake_tools_create_ticket, title: "Open one more ticket", body: "Note"), "OK."
    respond agents(:weekly_report).run_later
    deliver Turbo::StreamsChannel.turbo_stream_refresh_tag
    assert_selector ".decision-row", count: 4

    find(".approval__reason summary").click
    assert_equal "Let’s talk it over with the team first.", find(".approval__reason textarea").value
  end

  test "a broadcast never takes the cursor back to the reason box after the person moved it" do
    visit decisions_path
    find(".approval__reason summary").click
    find(".approval__reason textarea").click

    move_the_cursor_away_while_a_broadcast_lands
    assert_no_selector ".approval__reason textarea:focus"
  end

  test "a broadcast never takes the cursor back to a question's own answer box after the person moved it" do
    stub_replies tool_call(:ask_person, question: "Which price should we use?", options: [ { label: "List" }, { label: "Promotional" } ], recommended: 0), "OK."
    question = @dana.chats.start("Prepare a quote", model: ChatModel.default_for(@dana)).tap { respond(it) }.undecided_tool_calls.sole

    visit decisions_path(selected: question.id)
    find(".approval__reason summary", text: "Write something else").click
    find_field("Your answer").click

    move_the_cursor_away_while_a_broadcast_lands
    assert_no_selector "textarea[name=text]:focus"
  end

  test "a broadcast never takes the cursor back to a field of a connection's question after the person moved it" do
    fake_tools.asking("open_invoice", "Opens an invoice.", { "invoice" => {
      mode: "form", message: "Which invoice should I open?",
      requestedSchema: { type: "object", properties: {
        number: { type: "integer", title: "Invoice number" }, urgent: { type: "boolean", title: "Urgent" },
        currency: { type: "string", title: "Currency", enum: %w[ usd eur ] }, labels: { type: "array", title: "Labels", items: { type: "string", enum: %w[ refund invoice ] } }
      } }
    } }, title: "Open invoice") { "Opened." }
    stub_replies tool_call(:fake_tools_open_invoice), "OK."
    question = @dana.chats.start("Open the invoice", model: ChatModel.default_for(@dana)).tap { respond(it) }.undecided_tool_calls.sole

    visit decisions_path(selected: question.id)
    [ "Invoice number", "Urgent", "Currency", "refund" ].each do |field|
      find_field(field).click

      move_the_cursor_away_while_a_broadcast_lands
      assert_no_selector ".server-question__fields :focus"
    end
  end

  test "an answer begun to a connection's question stays through a refresh" do
    fake_tools.asking("open_invoice", "Opens an invoice.", { "invoice" => {
      mode: "form", message: "Which invoice should I open?",
      requestedSchema: { type: "object", properties: {
        number: { type: "integer", title: "Invoice number" }, urgent: { type: "boolean", title: "Urgent" },
        currency: { type: "string", title: "Currency", enum: %w[ usd eur ] }, labels: { type: "array", title: "Labels", items: { type: "string", enum: %w[ refund invoice ] } }
      } }
    } }, title: "Open invoice") { "Opened." }
    stub_replies tool_call(:fake_tools_open_invoice), "OK."
    question = @dana.chats.start("Open the invoice", model: ChatModel.default_for(@dana)).tap { respond(it) }.undecided_tool_calls.sole

    visit decisions_path(selected: question.id)
    fill_in "Invoice number", with: "42"
    check "Urgent"
    select "eur", from: "Currency"
    check "refund"
    find(".server-question__fields").click

    stub_replies tool_call(:fake_tools_create_ticket, title: "Open one more ticket", body: "Note"), "OK."
    respond agents(:weekly_report).run_later
    deliver Turbo::StreamsChannel.turbo_stream_refresh_tag
    assert_selector ".decision-row", count: 5

    assert_field "Invoice number", with: "42"
    assert_checked_field "Urgent"
    assert_select "Currency", selected: "eur"
    assert_checked_field "refund"
  end

  test "a draft on an empty Decisions holds off a decision arriving until it is cleared" do
    chats(:support_tickets_run, :weekly_report_run).each(&:destroy!)
    visit decisions_path
    find(".decision").send_keys(:enter)
    assert_text "Nothing is waiting for you"

    find(".composer__input").fill_in with: "A note for tomorrow’s meeting"
    page.execute_script(<<~JS)
      document.addEventListener("turbo:before-stream-render", event => {
        if (event.defaultPrevented) document.documentElement.dataset.refreshHeld = ""
      })
    JS
    stub_replies tool_call(:fake_tools_create_ticket, title: "Open one more ticket", body: "Note"), "OK."
    respond agents(:weekly_report).run_later
    deliver Turbo::StreamsChannel.turbo_stream_refresh_tag

    assert_selector "html[data-refresh-held]", visible: :all
    assert_field with: "A note for tomorrow’s meeting"
    assert_text "Nothing is waiting for you"

    find(".composer__input").fill_in with: ""
    assert_selector ".decisions-queue__view[aria-current=page]", text: /Now\s+1/
  end

  test "a draft on an empty Decisions lets the person's own change land on the page" do
    chats(:support_tickets_run, :weekly_report_run).each(&:destroy!)
    visit decisions_path
    find(".decision").send_keys(:enter)
    assert_text "Nothing is waiting for you"

    find(".composer__input").fill_in with: "A note for tomorrow’s meeting"
    open_jump_panel_menu_of @chat.title
    click_on "Pin"

    assert_text "Pinned the chat."
    assert_field with: "A note for tomorrow’s meeting"
  end

  test "on a phone, a sideways swipe on the card moves to the next or previous decision without deciding, and other drags do nothing" do
    chats(:weekly_report_run).destroy!
    first, second = ruby_llm_tool_calls(:ticket_request, :support_tickets_run)
    page.current_window.resize_to 390, 844
    visit decisions_path(selected: first.id)
    page.execute_script "window.visited = []; addEventListener('turbo:visit', ({ detail }) => visited.push(new URL(detail.url).search))"
    assert_equal "none", page.evaluate_script("getComputedStyle(document.documentElement).overscrollBehaviorX"), "the browser's own sideways swipe would go back a page as well"

    swipe :right
    assert_empty visited
    swipe :left
    assert_current_path decisions_path(selected: second.id)
    assert_text "2 / 2"

    swipe :down
    swipe :left
    assert_equal [ "?selected=#{second.id}" ], visited
    swipe :right
    assert_current_path decisions_path(selected: first.id)
    assert_text "1 / 2"
    assert_equal [ "?selected=#{second.id}", "?selected=#{first.id}" ], visited
    assert_equal [ first, second ], @dana.pending_decisions.to_a
  end

  test "on a wide screen the queue lies beside the open decision on the same sheet, and Snoozed lists what was put off" do
    page.current_window.resize_to 1280, 800
    visit decisions_path

    within("main.sheet.decisions") do
      assert_selector ".decisions-queue__view[aria-current=page]", text: /Now\s+3/
      assert_selector ".decision-row", count: 3
      assert_selector ".decision-row[aria-current=true]", text: "Open ticket"
    end
    assert_eventually("The queue isn't beside the decision") do
      find(".decision").evaluate_script("this.getBoundingClientRect().right") < find("#decisions_queue").evaluate_script("this.getBoundingClientRect().left")
    end

    within("#decisions_queue") { click_on "Snoozed" }
    assert_selector ".decisions-queue__view[aria-current=page]", text: /Snoozed\s+0/
    assert_text "You have no snoozed decisions"
    assert_no_selector ".decision"

    within("#decisions_queue") { click_on "Now" }
    click_button "Snooze"
    assert_selector ".decision", text: "Password reset email isn't arriving"
    within("#decisions_queue") { click_on "Snoozed" }
    assert_selector ".decision-row[aria-current=true]", count: 1, text: /Snoozed until/
    assert_selector ".decision", text: "Open ticket"
    assert_no_text "You have no snoozed decisions"
  end

  test "back on Now the queue never shows an old copy to press on while the fresh one loads" do
    visit decisions_path
    within("#decisions_queue") { click_on "Snoozed" }
    assert_text "You have no snoozed decisions"

    page.execute_script <<~JS
      window.previews = 0
      addEventListener("turbo:render", () => { if (document.documentElement.hasAttribute("data-turbo-preview")) previews++ })
    JS
    within("#decisions_queue") { click_on "Now" }

    assert_selector ".decision-row[aria-current=true]", text: "Open ticket"
    assert_equal 0, page.evaluate_script("previews")
  end

  test "on a phone the queue sits under the card, and with nothing waiting there is no queue at all" do
    chats(:support_tickets_run, :weekly_report_run).each(&:destroy!)
    page.current_window.resize_to 390, 844
    visit decisions_path

    assert_selector "#decisions_queue .decision-row", count: 1
    assert_eventually("The queue isn't under the card") do
      find(".decision").evaluate_script("this.getBoundingClientRect().bottom") < find("#decisions_queue").evaluate_script("this.getBoundingClientRect().top")
    end
    assert_no_horizontal_scroll

    find(".decision").send_keys(:enter)
    assert_text "Nothing is waiting for you"
    assert_no_selector "#decisions_queue"
  end

  private
    def visited
      page.evaluate_script("visited")
    end

    def another_decision_arrives
      waiting = all(".decision-row").size
      stub_replies tool_call(:fake_tools_create_ticket, title: "Open one more ticket", body: "Note"), "OK."
      @dana.chats.start("Open one more ticket", model: ChatModel.default_for(@dana), permission_mode: "ask").tap { respond(it) }
      deliver Turbo::StreamsChannel.turbo_stream_refresh_tag
      assert_selector ".decision-row", count: waiting + 1
    end

    def swipe(direction)
      x, y = page.evaluate_async_script(<<~JS)
        const [ done, source ] = [ arguments[0], document.querySelector(".decision__source") ]
        const aim = () => {
          source.scrollIntoView({ block: "center" })
          const { left, top, width, height } = source.getBoundingClientRect()
          done([ left + width / 2, top + height / 2 ])
        }
        const settle = (last) => requestAnimationFrame(() => requestAnimationFrame(() => scrollY === last ? aim() : settle(scrollY)))
        settle(scrollY)
      JS
      across, down = { left: [ -120, 10 ], right: [ 120, 10 ], down: [ 90, 200 ] }.fetch(direction)
      touch = ->(type, points) { page.driver.browser.page.command("Input.dispatchTouchEvent", type: type, touchPoints: points) }

      touch.("touchStart", [ { x: x, y: y } ])
      touch.("touchMove", [ { x: x + across / 2, y: y + down / 2 } ])
      touch.("touchMove", [ { x: x + across, y: y + down } ])
      touch.("touchEnd", [])
    end
end
