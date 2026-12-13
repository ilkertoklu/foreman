require "application_system_test_case"

class ChatTitleTest < ApplicationSystemTestCase
  setup do
    within_account accounts(:acme)
    @amy = users(:amy_acme)
    sign_in_as identities(:amy)
    @chat = @amy.chats.start("Budget draft", model: ChatModel.default_for(@amy))
    @chat.update!(title: "Budget draft")
  end

  test "a chat's title heads its sheet, and choosing it renames the chat right there" do
    page.current_window.resize_to 390, 844
    visit chat_path(@chat)

    within(".chat-head") do
      assert_selector "h1", text: "Budget draft"
      assert_no_field "Chat title"
      within("h1") { click_on "Rename" }
      assert_equal "Budget draft", find_field("Chat title").value
      assert_selector "#chat_title:focus"
      fill_in "Chat title", with: "October budget\n"
      assert_selector "h1", text: "October budget"
      assert_no_field "Chat title"
    end

    assert_equal "October budget · #{accounts(:acme).name}", page.title
    assert_no_selector ".chat-head__rename-form[aria-busy]", visible: :all
    assert_equal "October budget", @chat.reload.title
  end

  test "Escape puts the chat's title back, and leaving the field saves what was typed" do
    visit chat_path(@chat)

    within(".chat-head h1") { click_on "Rename" }
    find_field("Chat title").send_keys "A title I gave up on", :escape
    assert_no_field "Chat title"
    assert_selector ".chat-head h1", text: "Budget draft"
    assert_button "Rename", focused: true

    within(".chat-head h1") { click_on "Rename" }
    find_field("Chat title").send_keys "November budget"
    find(".chat-scroll").click
    assert_selector ".chat-head h1", text: "November budget"
    assert_no_selector ".chat-head__rename-form[aria-busy]", visible: :all
    assert_equal "November budget", @chat.reload.title
  end

  test "someone else's chat shows its title without a way to rename it" do
    sign_in_as identities(:mike)
    @chat.update!(project: projects(:budget))

    visit chat_path(@chat)
    within(".chat-head") do
      assert_selector "h1", text: "Budget draft"
      assert_no_button "Rename"
      assert_text "Read-only"
    end
  end
end
