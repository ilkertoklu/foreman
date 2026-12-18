require "test_helper"

class GuestAccessTest < ActionDispatch::IntegrationTest
  ALLOWED = [ %w[ chats index GET ], %w[ chats show GET ], %w[ profiles show GET ], %w[ profiles update PATCH ], %w[ profiles update PUT ], %w[ profiles/themes update PATCH ], %w[ profiles/themes update PUT ] ].freeze

  setup do
    @guest = users(:customer_acme)
    @shown = users(:amy_acme).chats.start("How is the budget doing?", model: ChatModel.default_for(users(:amy_acme)), project: projects(:budget))
    @shown.show_to_guests
    @hidden = users(:amy_acme).chats.start("Internal matter", model: ChatModel.default_for(users(:amy_acme)), project: projects(:budget))

    within_account accounts(:acme)
    sign_in_as @guest.identity
  end

  test "every page, form and file in the account is closed to a guest except reading the chats shown to them, their name, the theme of their browser and leaving" do
    reached = account_routes.filter_map do |route, verb, controller, action|
      process verb.downcase.to_sym, accounts(:acme).slug + route.format(route.required_parts.index_with { @shown.id.to_s }), headers: { "Accept" => "text/html" }
      [ controller, action, verb ] unless response.not_found? || (response.redirect? && response.location == chats_url)
    end

    assert_operator account_routes.size, :>, 80
    assert_equal ALLOWED.sort, reached.uniq.sort
  end

  test "the account's home and a new chat take a guest to the chats shown to them" do
    get root_path
    assert_redirected_to chats_url

    get new_chat_path
    assert_redirected_to chats_url

    get new_chat_path(format: :json)
    assert_response :not_found
  end

  test "a guest lists and reads only the chats shown to them" do
    get chats_path
    assert_response :success
    assert_select "a[href=?]", chat_path(@shown)
    assert_select "a[href=?]", chat_path(@hidden), count: 0
    assert_select "a[href=?]", new_chat_path, count: 0

    get chat_path(@shown)
    assert_response :success
    assert_select "main form", count: 0
    assert_select "textarea", count: 0

    get chat_path(@hidden)
    assert_redirected_to chats_path
  end

  test "a guest changes only their own name, and leaves on their own" do
    patch profile_path, params: { user: { name: "Dana Brooks", instructions: "Show me everything" } }
    assert_redirected_to profile_path
    assert_equal "Dana Brooks", @guest.reload.name
    assert_nil @guest.instructions

    get profile_path
    assert_select "main input[name='user[name]']"
    assert_select "main textarea", count: 0
    assert_select "#memories_title, #sessions_title", count: 0

    patch profile_path(format: :json), params: { user: { name: "Someone else" } }
    assert_response :not_found

    delete user_path(users(:mike_acme))
    assert_response :forbidden
    assert_not users(:mike_acme).reload.deactivated?

    delete user_path(@guest)
    assert_redirected_to session_menu_url(script_name: "")
    assert @guest.reload.deactivated?
    assert_empty @guest.invited_projects

    get chat_path(@shown)
    assert_response :not_found
  end

  test "a guest posts nothing to a chat shown to them" do
    assert_no_difference -> { Message.count } do
      post chat_messages_path(@shown), params: { message: { content: "Let me ask too" } }
      assert_response :not_found
      post chat_forks_path(@shown, message_id: @shown.messages.last.id)
      assert_response :not_found
    end
  end

  test "a chat hidden again, or a guest let out of the project, is gone at once" do
    @shown.hide_from_guests
    get chat_path(@shown)
    assert_redirected_to chats_path

    @shown.show_to_guests
    projects(:budget).seat([])
    get chat_path(@shown)
    assert_redirected_to chats_path
  end

  private
    def account_routes
      @account_routes ||= Rails.application.routes.routes.filter_map do |route|
        controller, action = route.defaults.values_at(:controller, :action)
        klass = "#{controller.to_s.camelize}Controller".safe_constantize
        next unless klass && klass < ApplicationController && klass._process_action_callbacks.any? { it.filter == :require_account && it.kind == :before }

        [ route, route.verb.split("|").first.presence || "GET", controller, action ]
      end
    end
end
