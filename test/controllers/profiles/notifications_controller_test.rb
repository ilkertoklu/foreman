require "test_helper"

class Profiles::NotificationsControllerTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    sign_in_as identities(:mike)
  end

  test "a person picks what they hear about" do
    patch profile_notifications_path, params: { user: { push_decisions: "0", push_chat_finished: "1", push_run_failed: "0" } }, as: :turbo_stream

    assert_response :no_content
    user = users(:mike_acme).reload
    assert_not user.wants_push?(:decisions)
    assert user.wants_push?(:chat_finished)
    assert_not user.wants_push?(:run_failed)
  end
end
