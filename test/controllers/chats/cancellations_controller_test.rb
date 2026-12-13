require "test_helper"

class Chats::CancellationsControllerTest < ActionDispatch::IntegrationTest
  test "cancelling asks the running answer to end" do
    within_account accounts(:acme)
    sign_in_as identities(:amy)
    chat = users(:amy_acme).chats.start("Write a long report", model: ChatModel.default_for(users(:amy_acme)))

    post chat_cancellation_path(chat)

    assert_response :no_content
    assert chat.reload.cancelled?
  end
end
