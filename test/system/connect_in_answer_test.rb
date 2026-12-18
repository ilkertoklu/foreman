require "application_system_test_case"

class ConnectInAnswerTest < ApplicationSystemTestCase
  include ActiveJob::TestHelper

  setup do
    within_account accounts(:acme)
    @amy = users(:amy_acme)
    sign_in_as identities(:amy)
  end

  teardown do
    page.current_window.resize_to 1440, 900
  end

  test "on a phone, Connect opens the same dialog as the connections page, and Not now lets the answer go on without the service" do
    page.current_window.resize_to 390, 844
    chat = waiting_to_connect "atlassian", then: "Without Confluence, here’s what I can tell you."

    visit chat_path(chat)
    within(".connect-request") { click_on "Connect" }
    within "dialog[open]" do
      assert_selector "h2", text: "Jira and Confluence"
      assert_text "Atlassian"
      assert_button "Continue"
      click_on "Cancel"
    end
    assert_no_selector "dialog[open]"

    within(".connect-request") { click_on "Not now" }
    assert_no_selector ".connect-request"
    perform_enqueued_jobs

    visit chat_path(chat)
    assert_text "Without Confluence, here’s what I can tell you."
  end

  test "the Connect dialog stays open while the chat behind it catches up" do
    chat = waiting_to_connect "atlassian", then: "Without Confluence, here’s what I can tell you."
    visit chat_path(chat)
    stop_listening_to_broadcasts

    within(".connect-request") { click_on "Connect" }
    assert_selector "dialog[open]", text: "Jira and Confluence"
    deliver chat.current_state_for(@amy)

    assert_selector "dialog[open]", text: "Jira and Confluence"
    assert_equal true, page.evaluate_script("document.querySelector(':modal') !== null")
  end

  private
    def waiting_to_connect(service, then:)
      stub_replies tool_call(:connect_service, service: service), binding.local_variable_get(:then)
      @amy.chats.start("What’s on today?", model: ChatModel.default_for(@amy)).tap { respond(it) }
    end
end
