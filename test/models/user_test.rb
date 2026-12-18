require "test_helper"

class UserTest < ActiveSupport::TestCase
  include ActionCable::TestHelper

  test "reconnecting a group of people reads their identities in one go" do
    account = accounts(:acme)

    assert_broadcasts "action_cable/#{identities(:mike).to_gid_param}", 1 do
      assert_queries_count(2) { account.users.reconnect_streams }
    end
  end

  test "what the person wrote about themselves reaches every chat" do
    user = users(:amy_acme)
    user.update!(instructions: "I'm the finance manager. Give figures in thousands.")

    system = sent_instructions(user.chats.start("Budget", model: ChatModel.default_for(user)).tap { respond(it) })
    assert_match "Amy Young said this about themselves and their preferences:\nI'm the finance manager. Give figures in thousands.", system
  end
end
