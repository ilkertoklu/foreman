require "application_system_test_case"

class StreamCatchUpTest < ApplicationSystemTestCase
  setup do
    within_account accounts(:acme)
    @amy = users(:amy_acme)
    sign_in_as identities(:amy)
  end

  test "a chat page whose stream comes back catches up on what changed while it was away" do
    chat = @amy.chats.start("Summarize the quotes", model: ChatModel.default_for(@amy))

    visit chat_path(chat)
    assert_selector ".chat-status--responding"
    away_from "turbo-cable-stream-source[channel=ChatStreamChannel][data-controller=stream-catch-up]" do
      Chat.where(id: chat.id).update_all(status: "idle")
    end

    assert_selector ".chat-status--stopped", visible: :all
    assert_no_selector ".chat-status--responding"
  end

  test "the decisions page catches up on a decision asked while its stream was away" do
    sign_in_with_decisions_waiting

    visit decisions_path
    assert_selector ".decisions-queue__view[aria-current=page]", text: /Now\s+3/
    stub_replies tool_call(:fake_tools_create_ticket, title: "Open another ticket", body: "Note"), "OK."
    away_from(queue_stream) { respond agents(:weekly_report).run_later }

    assert_selector ".decisions-queue__view[aria-current=page]", text: /Now\s+4/
  end

  test "the decisions page catches up when a refresh renders a queue that has changed since" do
    sign_in_with_decisions_waiting
    visit decisions_path
    assert_selector "#{queue_stream}[connected]", visible: :all
    page.execute_script(<<~JS)
      addEventListener("turbo:before-render", (event) => {
        event.preventDefault()
        window.renderHeld = event.detail.resume
        document.documentElement.dataset.renderHeld = ""
      }, { once: true })
    JS

    stub_replies tool_call(:fake_tools_create_ticket, title: "Open another ticket", body: "Note"), "OK."
    respond agents(:weekly_report).run_later
    deliver Turbo::StreamsChannel.turbo_stream_refresh_tag
    assert_selector "html[data-render-held]", visible: :all
    stub_replies tool_call(:fake_tools_create_ticket, title: "Open a third ticket", body: "Note"), "OK."
    respond agents(:support_tickets).run_later
    page.execute_script("renderHeld()")

    assert_selector ".decisions-queue__view[aria-current=page]", text: /Now\s+5/
  end

  test "the home page catches up on a decision asked while its stream was away" do
    sign_in_with_decisions_waiting

    visit new_chat_path
    assert_selector "#home_waiting", text: "3 decisions waiting for you"
    stub_replies tool_call(:fake_tools_create_ticket, title: "Open another ticket", body: "Note"), "OK."
    away_from(queue_stream) { respond agents(:weekly_report).run_later }

    assert_selector "#home_waiting", text: "4 decisions waiting for you"
  end

  test "a draft on the home page holds off a decision arriving until it is cleared" do
    sign_in_with_decisions_waiting
    visit new_chat_path
    assert_selector "#{queue_stream}[connected]", visible: :all

    find(".composer__input").fill_in with: "A note for tomorrow’s meeting"
    page.execute_script(<<~JS)
      document.addEventListener("turbo:before-visit", event => {
        if (event.defaultPrevented) document.documentElement.dataset.refreshHeld = ""
      })
    JS
    stub_replies tool_call(:fake_tools_create_ticket, title: "Open another ticket", body: "Note"), "OK."
    respond agents(:weekly_report).run_later
    deliver Turbo::StreamsChannel.turbo_stream_refresh_tag

    assert_selector "html[data-refresh-held]", visible: :all
    assert_field with: "A note for tomorrow’s meeting"
    assert_selector "#home_waiting", text: "3 decisions waiting for you"

    find(".composer__input").fill_in with: ""
    assert_selector "#home_waiting", text: "4 decisions waiting for you"
  end

  test "a file attached or a choice made on the home page holds off a decision arriving, though nothing is typed" do
    accounts(:globex).update!(web_search_enabled: true)
    sign_in_with_decisions_waiting
    visit new_chat_path
    assert_selector "#{queue_stream}[connected]", visible: :all

    find(".composer input[type=file][multiple]", visible: :all).attach_file(file_fixture("invoice.pdf").to_s)
    click_on "Attach files and more options"
    within("#composer_more") { find("label.composer__web", text: "Search the web").click }
    send_keys :escape
    page.execute_script(<<~JS)
      document.addEventListener("turbo:before-visit", event => {
        if (event.defaultPrevented) document.documentElement.dataset.refreshHeld = ""
      })
    JS
    stub_replies tool_call(:fake_tools_create_ticket, title: "Open another ticket", body: "Note"), "OK."
    respond agents(:weekly_report).run_later
    deliver Turbo::StreamsChannel.turbo_stream_refresh_tag

    assert_selector "html[data-refresh-held]", visible: :all
    assert_selector ".composer__files .file-chip", text: "invoice.pdf"
    assert_button "Turn off web search"
    assert_selector "#home_waiting", text: "3 decisions waiting for you"
  end

  test "an agent's run list catches up on a run that started while its stream was away" do
    agent = agents(:daily_summary)

    visit agent_path(agent)
    assert_text "Hasn’t run yet"
    run = nil
    away_from("turbo-cable-stream-source[channel=AgentRunsChannel]") { run = agent.run_later }

    assert_selector "##{dom_id(run)}"
    assert_no_text "Hasn’t run yet"
  end

  test "the jump panel and the person's menu catch up on an account renamed while their stream was away" do
    visit new_chat_path
    away_from("turbo-cable-stream-source[channel=NavigationNamesChannel]") { accounts(:acme).update!(name: "Atlas Grocers") }

    assert_selector ".jump-panel__item--project", text: "Atlas Grocers", visible: :all
    assert_selector "#user-menu [data-account-name]", text: "Atlas Grocers", visible: :all
  end

  private
    def sign_in_with_decisions_waiting
      within_account accounts(:globex)
      sign_in_as identities(:dana)
    end

    def queue_stream
      "turbo-cable-stream-source[signed-stream-name='#{Turbo::StreamsChannel.signed_stream_name([ users(:dana_globex), :decision_queue ])}']"
    end

    def away_from(stream)
      assert_selector "#{stream}[connected]", visible: :all
      page.execute_script("window.awayStream = document.querySelector(arguments[0]); awayStream.remove()", stream)
      assert_no_selector stream, visible: :all
      yield
      page.execute_script("document.body.append(awayStream)")
    end
end
