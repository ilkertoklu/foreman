require "test_helper"

class Chats::TitlesControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
    @chat = users(:amy_acme).chats.start("Budget draft", model: ChatModel.default_for(users(:amy_acme)))
  end

  test "renaming saves the title, puts it in the jump panel and tells everyone watching the chat" do
    assert_turbo_stream_broadcasts [ @chat, :messages ], count: 3 do
      patch chat_title_path(@chat), params: { chat: { title: "October budget" } }, as: :turbo_stream
    end

    assert_turbo_stream action: :update, target: dom_id(@chat, :jump_panel_title) do
      assert_select "template", "October budget"
    end
    assert_equal "October budget", @chat.reload.title
  end

  test "the jump panel's menu fetches the rename form into its dialog, drawn with the title it has now" do
    get chat_path(@chat)
    assert_select "#jump_panel a[href=?][data-turbo-frame=dialog_form]", edit_chat_title_path(@chat), text: /Rename/
    assert_select "#jump_panel_dialog turbo-frame#dialog_form:empty"

    get edit_chat_title_path(@chat), headers: { "Turbo-Frame" => "dialog_form" }
    assert_select "turbo-frame#dialog_form form[action=?]", chat_title_path(@chat) do
      assert_select "input[name='chat[title]'][value=?][autofocus]", "Budget draft"
    end
  end

  test "only the chat's own person renames it" do
    sign_in_as identities(:mike)

    get edit_chat_title_path(@chat)
    assert_response :not_found

    patch chat_title_path(@chat), params: { chat: { title: "Someone else’s title" } }, as: :turbo_stream
    assert_response :not_found
    assert_equal "Budget draft", @chat.reload.title
  end
end
