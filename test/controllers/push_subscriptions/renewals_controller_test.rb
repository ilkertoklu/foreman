require "test_helper"

class PushSubscriptions::RenewalsControllerTest < ActionDispatch::IntegrationTest
  include PushTestHelper

  test "a service worker hands over the browser's new address without a session or a CSRF token" do
    old = subscribe(users(:amy_acme))
    elsewhere = subscribe(users(:zoe_globex))
    renewed = { endpoint: "https://fcm.googleapis.com/fcm/send/device-1b", p256dh_key: old.p256dh_key, auth_key: "bmV3LWF1dGg" }

    post push_subscription_renewal_path, params: { old_endpoint: old.endpoint, old_auth_key: old.auth_key, push_subscription: renewed }, as: :json

    assert_response :no_content
    assert_equal [ renewed[:endpoint] ] * 2, [ old, elsewhere ].map { it.reload.endpoint }
  end
end
