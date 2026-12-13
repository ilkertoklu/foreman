require "test_helper"

class ErrorResponsesTest < ActionDispatch::IntegrationTest
  setup do
    within_account accounts(:acme)
    @detailed = Rails.application.env_config["action_dispatch.show_detailed_exceptions"]
    Rails.application.env_config["action_dispatch.show_detailed_exceptions"] = false
  end

  teardown { Rails.application.env_config["action_dispatch.show_detailed_exceptions"] = @detailed }

  test "someone outside the account gets the not found page, not an empty response" do
    sign_in_as identities(:zoe)

    get root_path

    assert_response :not_found
    assert_select "h1", "This page couldn’t be found"
  end

  test "a member on an owner's page gets the forbidden page" do
    sign_in_as identities(:mike)

    get billing_path

    assert_response :forbidden
    assert_select "h1", "This page is closed to you"
  end
end
