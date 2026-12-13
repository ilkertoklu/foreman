require "test_helper"

class Teams::MessagesControllerTest < ActionDispatch::IntegrationTest
  include TeamsBotTestHelper

  test "a signed message is taken in for answering" do
    assert_enqueued_with job: TeamsBot::ReceiveJob do
      post teams_messages_path, params: teams_activity("Hello").to_json,
        headers: { "Authorization" => "Bearer #{bot_framework_token}", "Content-Type" => "application/json" }
    end

    assert_response :ok
  end

  test "an unsigned message, or one claiming another service, is refused" do
    assert_no_enqueued_jobs do
      post teams_messages_path, params: teams_activity("Hello").to_json, headers: { "Content-Type" => "application/json" }
      assert_response :unauthorized

      post teams_messages_path, params: teams_activity("Hello", serviceUrl: "https://attacker.example/").to_json,
        headers: { "Authorization" => "Bearer #{bot_framework_token}", "Content-Type" => "application/json" }
      assert_response :unauthorized
    end
  end

  test "other activities, like reactions, are acknowledged and dropped" do
    assert_no_enqueued_jobs do
      post teams_messages_path, params: teams_activity(nil, type: "messageReaction").to_json,
        headers: { "Authorization" => "Bearer #{bot_framework_token}", "Content-Type" => "application/json" }
    end

    assert_response :ok
  end
end
