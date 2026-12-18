require "test_helper"

class ChatsHelperTest < ActionView::TestCase
  include ApplicationHelper, ApprovalsHelper

  setup { @user = users(:amy_acme) }

  test "a reply error that names the support address links it, and says the rest as it is" do
    email = Rails.application.config.x.support_email
    page = Nokogiri::HTML5.fragment(with_support_email_linked("If the problem continues, write to #{email}."))

    assert_equal "If the problem continues, write to #{email}.", page.text
    assert_equal "mailto:#{email}", page.at_css("a.link")["href"]
    assert_equal "Try again in a little while.", with_support_email_linked("Try again in a little while.")
  end

  test "asks about a page or a file until a tool is connected, then about the tool" do
    assert_equal [ "Read a page", "Summarize a file" ], prompts_to_ask(@user).map(&:label)

    connect "gitlab"

    assert_includes prompts_to_ask(@user).map(&:label), "What’s holding up the release"
    assert_not_includes prompts_to_ask(@user).map(&:label), "Read a page"
  end

  test "a change asks whoever decides it to act; anyone else, the chat's creator too, reads whose approval it waits on" do
    mike = users(:mike_acme)
    agent = agents(:daily_summary)
    agent.update_approvers [ mike ]
    agent.update!(connection_ids: [ connect_fake_tools(@user).id ])
    stub_replies tool_call(:fake_tools_create_ticket, title: "Approver", body: "Note"), tool_call(:fake_tools_create_ticket, title: "Own", body: "Note"), "OK."
    run = agent.run_later.tap { respond(it) }
    own = @user.chats.start("Open ticket", model: ChatModel.default_for(@user)).tap { respond(it) }

    assert_equal "Waiting for Mike Davis to approve before it can go on.", waiting_status(Chat::Wait.new(run, viewer: @user))
    assert_equal "An action is waiting for Mike Davis to approve.", waiting_status(Chat::Wait.new(run, viewer: @user), announced: true)
    assert_equal "Waiting for your approval.", waiting_status(Chat::Wait.new(run, viewer: mike))
    assert_equal "An action is waiting for your approval.", waiting_status(Chat::Wait.new(own, viewer: @user), announced: true)
    assert_equal "Waiting for Amy Young to approve before it can go on.", waiting_status(Chat::Wait.new(own, viewer: nil))
  end

  private
    def connect(key)
      @user.connections.create!(integration_key: key, status: :connected, access_token: "t")
    end
end
