require "test_helper"

class Chat::ComposerTest < ActiveSupport::TestCase
  setup do
    @user = users(:amy_acme)
  end

  test "a new chat offers the models with the asked one chosen, or the recommended one" do
    composer = Chat::Composer.new(@user, picks_model: true, starting: true)
    assert_equal composer.picker.recommended.key, composer.selected_model.key

    asked = composer.picker.all.last
    assert_equal asked.key, Chat::Composer.new(@user, picks_model: true, model: asked, starting: true).selected_model.key
    assert_nil Chat::Composer.new(@user, starting: true).picker
  end

  test "a new chat offers the permission modes the account allows, starting from the default or the one asked for" do
    assert_equal Chat::DEFAULT_PERMISSION_MODE, Chat::Composer.new(@user, starting: true).permission_mode
    assert_equal "ask", Chat::Composer.new(@user, starting: true, permission_mode: "ask").permission_mode
    assert_equal Chat::DEFAULT_PERMISSION_MODE, Chat::Composer.new(@user, starting: true, permission_mode: "everything").permission_mode

    @user.account.update!(changes_disabled: true)
    assert_nil Chat::Composer.new(@user, starting: true).permission_mode
  end

  test "a chat's own mode shows while it can be relaxed" do
    chat = @user.chats.start("Open ticket", model: ChatModel.default_for(@user), permission_mode: "ask")
    assert_equal "ask", Chat::Composer.new(@user, chat: chat).permission_mode

    chat.update_columns(forked_from_id: chat.messages.first.id)
    assert_nil Chat::Composer.new(@user, chat: chat.reload).permission_mode
  end

  test "web search is offered only where the account allows it and some model can search, and is on only when asked" do
    assert_not Chat::Composer.new(@user, picks_model: true, web_search: true).web_search_offered?

    @user.account.update!(web_search_enabled: true)
    assert Chat::Composer.new(@user, picks_model: true, web_search: false).web_search_offered?
    assert_not Chat::Composer.new(@user, picks_model: true, web_search: false).web_search_on?
    assert_not Chat::Composer.new(@user, picks_model: true).web_search_offered?, "a box that doesn't send the switch doesn't offer it"
    assert Chat::Composer.new(@user, picks_model: true, web_search: true).web_search_on?
  end

  test "only a new chat lists the projects it may start in" do
    assert_equal @user.visible_projects.hq_first.alphabetically.to_a, Chat::Composer.new(@user, starting: true).projects
    assert_empty Chat::Composer.new(@user).projects
  end
end
