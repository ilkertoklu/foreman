require "application_system_test_case"

class EditingADraftTest < ApplicationSystemTestCase
  include ActionView::RecordIdentifier

  setup do
    within_account accounts(:acme)
    @amy = users(:amy_acme)
    connect_fake_tools(@amy)
    fake_tools.tool("send_message", "Sends an email.", { to: :string, body: :string }, title: "Send email") { "Sent." }
    @chat = @amy.chats.start("Write to Matt and Ellie", model: ChatModel.default_for(@amy), permission_mode: "ask")
    stub_replies reply_with(tool_calls: [ tool_call(:fake_tools_send_message, to: "matt@example.com", body: "Hi Matt"),
      tool_call(:fake_tools_send_message, to: "ellie@example.com", body: "Hi Ellie") ]), "OK."
    respond(@chat)
    @to_matt, @to_ellie = @chat.undecided_tool_calls.order(:id).to_a
    sign_in_as identities(:amy)
  end

  test "a draft edited in the chat keeps its text while another is decided, and goes as edited, also when allowed for the rest of the chat" do
    visit chat_path(@chat)
    within("##{dom_id(@to_ellie)}") { find(".approval__editor").send_keys(:end, ", see you tomorrow.") }

    within("##{dom_id(@to_matt)}") { click_on "Approve" }
    assert_selector "##{dom_id(@to_matt)}.approval--signed"
    assert_equal "Hi Ellie, see you tomorrow.", find("##{dom_id(@to_ellie)} .approval__editor").value

    within("##{dom_id(@to_ellie)}") { click_on "Allow for this chat: Send email" }
    assert_selector "##{dom_id(@to_ellie)}.approval--signed"
    assert_equal [ "Hi Matt", "Hi Ellie, see you tomorrow." ], [ @to_matt.reload, @to_ellie.reload ].map { Decision.new(it).edited_arguments["body"] }
    assert_equal "approved", @to_ellie.approval
    assert_includes @chat.reload.allowed_tool_names, "fake_tools_send_message"
  end

  test "a reason begun in the chat keeps its text while another card is decided" do
    visit chat_path(@chat)
    within("##{dom_id(@to_ellie)}") do
      find(".approval__reason summary").click
      find(".approval__reason textarea").send_keys("Ellie is off this week.")
    end

    within("##{dom_id(@to_matt)}") { click_on "Approve" }
    assert_selector "##{dom_id(@to_matt)}.approval--signed"
    assert_equal "Ellie is off this week.", find("##{dom_id(@to_ellie)} .approval__reason textarea").value
  end
end
