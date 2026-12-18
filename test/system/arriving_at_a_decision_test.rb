require "application_system_test_case"

class ArrivingAtADecisionTest < ApplicationSystemTestCase
  include ActionView::RecordIdentifier

  AT_THE_END = "(({ scrollTop, scrollHeight, clientHeight }) => scrollHeight - scrollTop - clientHeight < 1)(document.querySelector('.chat-scroll'))"

  setup do
    within_account accounts(:acme)
    @amy = users(:amy_acme)
    agent = agents(:daily_summary)
    agent.update!(connection_ids: [ connect_fake_tools(@amy).id ])
    stub_replies tool_call(:fake_tools_list_tickets, status: "open"), tool_call(:fake_tools_search_documents, query: "invoice"),
      reply_with(tool_calls: [ tool_call(:fake_tools_create_ticket, title: "Duplicate invoice", body: "Atlas Grocers"), tool_call(:fake_tools_delete_ticket, number: "1042") ]),
      "OK."
    @run = agent.run_later(trigger: :webhook, input: "My invoice was issued twice.").tap { respond(it) }.reload
    @decision, @next_decision = @run.undecided_tool_calls.order(:id).to_a
    sign_in_as identities(:amy)
  end

  test "O on Decisions opens the run's chat at the decision with the reads before it unfolded, and a late catch-up leaves it there" do
    visit decisions_path(selected: @decision.id)
    find("body").send_keys("o")

    assert_arrived_at_the_decision
    page.evaluate_async_script <<~JS, dom_id(@decision)
      const [ card, settled ] = arguments
      Promise.all([ document.fonts.ready, ...document.getElementById(card).getAnimations().map((drift) => drift.finished) ])
        .then(() => requestAnimationFrame(() => requestAnimationFrame(settled)))
    JS
    still = place_of_the_decision
    stop_listening_to_broadcasts

    deliver @run.current_state_for(@amy)
    deliver Turbo::StreamsChannel.turbo_stream_action_tag(:append, target: "messages", template: %(<div class="message">One more line</div>))
    assert_text "One more line"
    page.evaluate_async_script "requestAnimationFrame(() => requestAnimationFrame(arguments[0]))"
    assert_in_delta still, place_of_the_decision, 1, "The decision moved"
    assert_selector "details.tool-call[open]", count: 2
  end

  test "a card already on the page holds still, and one a stream brings drifts in" do
    visit chat_path(@run)
    assert_equal 0, find("##{dom_id(@decision)}").evaluate_script("this.getAnimations().length")
    stop_listening_to_broadcasts

    page.execute_script "document.getElementById(arguments[0]).remove()", dom_id(@decision)
    deliver @run.current_state_for(@amy)

    assert_selector "##{dom_id(@decision)}.approval--arriving"
    assert_equal "approval-drift-in", find("##{dom_id(@decision)}").evaluate_script("this.getAnimations()[0].animationName")
    assert_selector "##{dom_id(@next_decision)}:not(.approval--arriving)"
  end

  test "on a phone, Open chat on the card opens the chat at the decision too" do
    page.current_window.resize_to(390, 844)
    visit decisions_path(selected: @decision.id)
    click_on "Open chat"

    assert_arrived_at_the_decision
  end

  test "on a laptop the whole card, its buttons too, arrives above the reply box and clear of the jump to the end" do
    page.current_window.resize_to(1280, 800)
    visit chat_path(@run, anchor: dom_id(@decision, :decision))

    assert_arrived_at_the_decision
    assert_the_whole_card_uncovered
  end

  test "on a phone the whole card, its buttons too, arrives above the reply box and clear of the jump to the end" do
    page.current_window.resize_to(390, 844)
    visit chat_path(@run, anchor: dom_id(@decision, :decision))

    assert_arrived_at_the_decision
    assert_the_whole_card_uncovered
  end

  test "a card taller than the chat arrives with its buttons in view, above the reply box and clear of the jump to the end" do
    @decision.update!(arguments: @decision.arguments.merge("body" => Array.new(60) { "Atlas Grocers invoice #{it + 1}" }.join("\n")))
    page.current_window.resize_to(390, 844)
    visit chat_path(@run, anchor: dom_id(@decision, :decision))

    assert_selector ".chat-main ##{dom_id(@decision)} .approval__actions"
    assert_eventually("Deny with a reason isn't in view") { in_view?("##{dom_id(@decision)} .approval__reason") }
    assert_eventually("The card's buttons aren't in view") { in_view?("##{dom_id(@decision)} .approval__actions") }
    assert_nothing_covers "##{dom_id(@decision)} :is(.approval__reason, .approval__actions)"
  end

  test "a link to the card from anywhere else, like a connection's way back, leaves the steps folded" do
    visit chat_path(@run, anchor: dom_id(@decision))

    assert_selector "##{dom_id(@decision)}"
    assert_no_selector "details[open]"
  end

  test "the chat opened any other way starts at the end with its steps folded" do
    visit chat_path(@run)

    assert_selector "##{dom_id(@next_decision)}"
    assert_no_selector "details[open]"
    assert_eventually("The chat isn't at its end") { at_the_end? }
  end

  test "the person scrolling takes the chat back from the decision, and it follows new messages to the end again" do
    visit chat_path(@run, anchor: dom_id(@decision, :decision))
    assert_arrived_at_the_decision

    scroll_the_chat_with_the_wheel by: 5000
    stop_listening_to_broadcasts
    deliver Turbo::StreamsChannel.turbo_stream_action_tag(:append, target: "messages", template: %(<div class="message" id="late">One more line</div>))

    assert_eventually("The chat didn't follow the new message") { in_view?("#late") }
  end

  private
    def assert_arrived_at_the_decision
      assert_selector ".chat-main ##{dom_id(@decision)}"
      assert_selector ".tool-group[open] details.tool-call[open]", count: 2
      assert_selector "details.tool-call[open] .tool-call__label", text: "Search documents"
      assert_eventually("The decision isn't in view") { head_in_view?("##{dom_id(@decision)}") }
      assert_eventually("The read just above the decision isn't in view") { last_read_partly_in_view? }
      assert_eventually("The next decision is in view too") { !in_view?("##{dom_id(@next_decision)}") }
      assert_button "Jump to the end"
    end

    def assert_the_whole_card_uncovered
      assert_eventually("The card runs past the chat's edge") { in_view?("##{dom_id(@decision)}") }
      assert_nothing_covers "##{dom_id(@decision)}"
    end

    def assert_nothing_covers(selector)
      assert_button "Approve"
      assert_button "Deny"

      assert_eventually("Something covers the card") { covered_parts_of(selector).empty? }
    end

    def covered_parts_of(selector)
      page.evaluate_script(<<~JS, selector)
        [ ...document.querySelectorAll(arguments[0]) ].flatMap((part) => {
          const overlap = (a, b) => a.left < b.right && b.left < a.right && a.top < b.bottom && b.top < a.bottom
          const controls = [ ...part.querySelectorAll("button, summary") ].filter((control) => {
            const { left, top, width, height } = control.getBoundingClientRect()
            return !control.contains(document.elementFromPoint(left + width / 2, top + height / 2))
          }).map((control) => control.textContent.trim())
          const jump = document.querySelector(".chat-jump .btn").getBoundingClientRect()
          return overlap(jump, part.getBoundingClientRect()) ? [ "Jump to the end", ...controls ] : controls
        })
      JS
    end

    def head_in_view?(selector)
      page.evaluate_script(<<~JS, selector)
        ((card, view) => card.top >= view.top - 1 && card.top + 100 <= view.bottom)(
          document.querySelector(arguments[0]).getBoundingClientRect(), document.querySelector(".chat-scroll").getBoundingClientRect())
      JS
    end

    def in_view?(selector)
      page.evaluate_script(<<~JS, selector)
        ((card, view) => card.top >= view.top - 1 && card.bottom <= view.bottom + 1)(
          document.querySelector(arguments[0]).getBoundingClientRect(), document.querySelector(".chat-scroll").getBoundingClientRect())
      JS
    end

    def last_read_partly_in_view?
      page.evaluate_script(<<~JS)
        ((step, view) => step.bottom > view.top && step.top < view.bottom)(
          [ ...document.querySelectorAll("details.tool-call[open]") ].at(-1).getBoundingClientRect(), document.querySelector(".chat-scroll").getBoundingClientRect())
      JS
    end

    def scroll_the_chat_with_the_wheel(by:)
      x, y = page.evaluate_script("(({ left, top, width, height }) => [ left + width / 2, top + height / 2 ])(document.querySelector('.chat-scroll').getBoundingClientRect())")
      page.driver.browser.page.command("Input.dispatchMouseEvent", type: "mouseWheel", x: x, y: y, deltaX: 0, deltaY: by)
      assert_eventually("The wheel never took the chat to its end") { at_the_end? }
    end

    def place_of_the_decision
      page.evaluate_script(<<~JS, dom_id(@decision))
        document.getElementById(arguments[0]).getBoundingClientRect().top - document.querySelector(".chat-scroll").getBoundingClientRect().top
      JS
    end

    def at_the_end?
      page.evaluate_script(AT_THE_END)
    end
end
