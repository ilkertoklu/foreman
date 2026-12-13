require "test_helper"

class Chats::DetailsControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
    @amy = users(:amy_acme)
  end

  test "the details say where the chat runs, what it reads, what it remembered and what it cost" do
    chat = @amy.chats.start("Budget draft", model: ChatModel.default_for(@amy), project: projects(:budget))
    stub_replies "OK."
    respond(chat)
    @amy.update!(instructions: "Short answers.")
    chat.memories.create!(user: @amy, content: "The budget year is 2026")

    get chat_details_path(chat)

    assert_response :success
    assert_select "turbo-frame##{ActionView::RecordIdentifier.dom_id(chat, :details)}"
    assert_select "dd a[href=?]", project_path(projects(:budget)), text: projects(:budget).name
    assert_select "dd", text: /Sample Model/
    assert_select ".chat-details__layer", 3
    assert_select ".chat-details__layer:not(.chat-details__layer--empty) a", text: "Yours"
    assert_select "dd a", text: "1 fact saved"
    assert_select "progress.chat-details__meter"
    assert_select ".chat-details__credits", text: /used .* credits/
  end

  test "without billing, the details don't say what the chat cost" do
    chat = @amy.chats.start("Budget draft", model: ChatModel.default_for(@amy)).tap { respond(it) }

    without_billing { get chat_details_path(chat) }

    assert_response :success
    assert_select ".chat-details__credits", count: 0
  end

  test "a chat with replies never says it has none, even when its context couldn't be measured" do
    chat = @amy.chats.start("Budget draft", model: ChatModel.default_for(@amy))
    get chat_details_path(chat)
    assert_select ".chat-details__muted", text: "No replies yet."

    chat.messages.create!(role: "assistant", content: "OK.")
    get chat_details_path(chat)
    assert_select "progress.chat-details__meter", false
    assert_select ".chat-details__muted", text: "No replies yet.", count: 0
    assert_select ".chat-details__muted", text: "Couldn’t measure how much context this chat uses."
  end

  test "only the chat's own person sees its details" do
    chat = @amy.chats.start("Budget draft", model: ChatModel.default_for(@amy))
    sign_in_as identities(:mike)

    get chat_details_path(chat)

    assert_response :not_found
  end
end
