require "test_helper"

class Chats::PermissionsControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:globex)
    sign_in_as identities(:dana)
    @chat = chats(:ticket_request)
  end

  test "the card offers to allow the tool for the rest of this chat, and nothing longer" do
    tool_call = ruby_llm_tool_calls(:ticket_request)

    get chat_path(@chat)
    assert_select "form##{dom_id(tool_call, :approval)}[action=?]", chat_tool_call_approval_path(@chat, tool_call)
    assert_select "button[name=in_chat][value='1'][form=?]", dom_id(tool_call, :approval)
    assert_select ".approval button", "Allow for this chat: Open ticket"
    assert_select ".approval button", text: /always/, count: 0

    post chat_tool_call_approval_path(@chat, tool_call), params: { in_chat: "1" }
    assert_redirected_to chat_path(@chat)
    assert_equal [ "fake_tools_create_ticket" ], @chat.reload.allowed_tool_names
  end

  test "the bar's approval mode switches the chat between asking first and allowing edits at once" do
    get chat_path(@chat)
    assert_select "##{dom_id(@chat, :permissions_trigger)}[aria-label='Changes: Ask first']"
    assert_select "#composer_modes input[name='chat[permission_mode]'][value=edits][form=?]", dom_id(@chat, :permissions)
    assert_select "form##{dom_id(@chat, :permissions)}[action=?]", chat_permissions_path(@chat)
    assert_select "#composer_modes input[value=everything][disabled]"

    patch chat_permissions_path(@chat), params: { chat: { permission_mode: "edits" } }, as: :turbo_stream
    assert_response :success
    assert_match "Changes: Allow edits", response.body
    assert @chat.reload.allows_edits?

    patch chat_permissions_path(@chat), params: { chat: { permission_mode: "ask" } }, as: :turbo_stream
    assert_not @chat.reload.allows_edits?
  end

  test "allowing everything is offered only where the account allows it" do
    patch chat_permissions_path(@chat), params: { chat: { permission_mode: "everything" } }
    assert_not @chat.reload.permits_everything?

    accounts(:globex).update!(allow_everything_enabled: true)
    get chat_path(@chat)
    assert_select "#composer_modes input[value=everything]:not([disabled])"

    patch chat_permissions_path(@chat), params: { chat: { permission_mode: "everything" } }
    assert_redirected_to chat_path(@chat)
    assert @chat.reload.allows_everything?
  end

  test "the tools allowed in the chat are listed and can be reset" do
    @chat.update!(allowed_tool_names: [ "fake_tools_create_ticket" ])

    get chat_path(@chat)
    assert_select "##{dom_id(@chat, :allowed_tools)} .badge", "Fake Tools · Open ticket"
    assert_select "##{dom_id(@chat, :permissions_trigger)}[aria-label^='Changes: 1 ']"

    delete chat_allowed_tools_path(@chat), as: :turbo_stream
    assert_response :success
    assert_empty @chat.reload.allowed_tool_names
  end

  test "no approval modes where changes are off for everyone" do
    accounts(:globex).update!(changes_disabled: true)

    get chat_path(@chat)
    assert_select "#composer_modes", count: 0
  end

  test "someone else can't change a chat's permissions" do
    sign_in_as identities(:zoe)

    patch chat_permissions_path(@chat), params: { chat: { permission_mode: "edits" } }
    assert_response :not_found
    delete chat_allowed_tools_path(@chat)
    assert_response :not_found
    assert_not @chat.reload.allows_edits?
  end
end
