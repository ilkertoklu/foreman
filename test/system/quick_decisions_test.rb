require "application_system_test_case"

class QuickDecisionsTest < ApplicationSystemTestCase
  include ActionView::RecordIdentifier

  setup do
    within_account accounts(:acme)
    @amy = users(:amy_acme)
    connect_fake_tools(@amy)
    fake_tools.tool("send_message", "Sends an email.", { to: :string, body: :string }, title: "Send email") { "Sent." }
    @chat = @amy.chats.start("Write to Mark and Olivia", model: ChatModel.default_for(@amy), permission_mode: "ask")
    stub_replies reply_with(tool_calls: [ tool_call(:fake_tools_send_message, to: "mark@example.com", body: "Hi Mark"),
      tool_call(:fake_tools_send_message, to: "olivia@example.com", body: "Hi Olivia") ]), "OK."
    respond(@chat)
    @to_mark, @to_olivia = @chat.undecided_tool_calls.order(:id).to_a
    sign_in_as identities(:amy)
  end

  test "a card approved in the chat while the answer to the one before is still arriving is approved too" do
    visit chat_path(@chat)
    answer_slowly(to: @to_mark, until_sending: @to_olivia)

    within("##{dom_id(@to_mark)}") { click_on "Approve" }
    assert_selector "##{dom_id(@to_mark)}.approval--signed"
    within("##{dom_id(@to_olivia)}") { click_on "Approve" }

    assert_selector "##{dom_id(@to_olivia)}.approval--signed"
    assert_equal %w[ approved approved ], [ @to_mark.reload, @to_olivia.reload ].map(&:approval)
  end

  test "a card allowed for the rest of the chat while the answer to the one before is still arriving is allowed too" do
    visit chat_path(@chat)
    answer_slowly(to: @to_mark, until_sending: @to_olivia)

    within("##{dom_id(@to_mark)}") { click_on "Deny" }
    assert_selector "##{dom_id(@to_mark)}.approval--signed"
    within("##{dom_id(@to_olivia)}") { click_on "Allow for this chat: Send email" }

    assert_selector "##{dom_id(@to_olivia)}.approval--signed"
    assert_equal %w[ denied approved ], [ @to_mark.reload, @to_olivia.reload ].map(&:approval)
    assert_includes @chat.reload.allowed_tool_names, "fake_tools_send_message"
  end

  test "on a phone, a card approved in the chat while the answer to the one before is still arriving is approved too" do
    page.current_window.resize_to 390, 844
    visit chat_path(@chat)
    answer_slowly(to: @to_mark, until_sending: @to_olivia)

    within("##{dom_id(@to_mark)}") { click_on "Approve" }
    assert_selector "##{dom_id(@to_mark)}.approval--signed"
    within("##{dom_id(@to_olivia)}") { click_on "Approve" }

    assert_selector "##{dom_id(@to_olivia)}.approval--signed"
    assert_equal %w[ approved approved ], [ @to_mark.reload, @to_olivia.reload ].map(&:approval)
  end

  test "on a phone, Approve on Decisions approves the card even when Decisions refreshes while the approval is on its way" do
    page.current_window.resize_to 390, 844
    visit decisions_path(selected: @to_mark.id)
    hold_the_decision_until_a_refresh_arrives

    click_on "Approve"

    assert_text "1 / 1"
    assert_equal "approved", @to_mark.reload.approval
  end

  test "Enter on Decisions approves the card even when Decisions refreshes while the approval is on its way" do
    visit decisions_path(selected: @to_mark.id)
    hold_the_decision_until_a_refresh_arrives

    find(".decision").send_keys(:enter)

    assert_text "1 / 1"
    assert_equal "approved", @to_mark.reload.approval
  end

  test "Shift+A on Decisions allows the change for the chat even when Decisions refreshes while it is on its way" do
    visit decisions_path(selected: @to_mark.id)
    hold_the_decision_until_a_refresh_arrives

    find("body").send_keys([ :shift, "a" ])

    assert_text "Nothing is waiting for you"
    assert_equal %w[ approved approved ], [ @to_mark.reload, @to_olivia.reload ].map(&:approval)
  end

  private
    def hold_the_decision_until_a_refresh_arrives
      page.execute_script <<~JS, Turbo::StreamsChannel.turbo_stream_refresh_tag
        const [ refresh ] = arguments
        const send = window.fetch
        window.fetch = (url, options) => {
          if (options?.method?.toUpperCase() !== "POST") return send(url, options)

          window.fetch = send
          const refreshed = new Promise((resolve) => addEventListener("turbo:before-visit", resolve, { once: true }))
          Turbo.renderStreamMessage(refresh)
          return refreshed.then(() => send(url, options))
        }
      JS
    end

    def answer_slowly(to:, until_sending:)
      page.execute_script <<~JS, [ dom_id(to, :approval), dom_id(to, :denial) ], dom_id(until_sending, :approval)
        const [ slowForms, followingForm ] = arguments
        let arrive
        const arrived = new Promise((resolve) => arrive = resolve)
        let read = Promise.resolve()

        let slowFormSent = false
        addEventListener("turbo:submit-start", ({ target }) => slowFormSent ||= slowForms.includes(target.id))

        addEventListener("turbo:before-fetch-response", ({ detail: { fetchResponse: { response } } }) => {
          if (!slowFormSent) return
          slowFormSent = false

          const clone = response.clone.bind(response)
          response.clone = () => {
            const copy = clone()
            const text = copy.text.bind(copy)
            copy.text = () => {
              const body = arrived.then(text)
              read = body.then(() => new Promise((resolve) => setTimeout(resolve)))
              return body
            }
            return copy
          }
        })

        addEventListener("turbo:before-fetch-request", (event) => {
          if (event.target.id !== followingForm) return

          event.preventDefault()
          arrive()
          read.then(event.detail.resume)
        })
      JS
    end
end
