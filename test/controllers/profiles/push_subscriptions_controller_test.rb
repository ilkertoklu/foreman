require "test_helper"

class Profiles::PushSubscriptionsControllerTest < ActionDispatch::IntegrationTest
  include PushTestHelper

  setup do
    within_account accounts(:acme)
    sign_in_as identities(:mike)
    @keys = { p256dh_key: "BNcRdreALRFXTkOOUHK1EtK2wtaz5Ry4YfYCA_0QTpQtUbVlUls0VJXg7A8u-Ts1XbjhazAkj7I99e8QcYP7DkM", auth_key: "tBHItJI5svbpez7KI4CCXg" }
  end

  test "notifications keep their settings page while this browser can only subscribe once keys are set" do
    get profile_notifications_path
    assert_select "nav[aria-label=Settings] [aria-current=page]", "Notifications"
    assert_select "#notifications [data-controller=push][data-push-public-key-value=?]", PushTestHelper::KEY.public_key
    assert_select "#notification_events[data-controller=autosave] input[type=checkbox][name='user[push_decisions]'][checked]"

    stub_env "VAPID_PUBLIC_KEY" => nil
    get edit_profile_path
    assert_select "nav[aria-label=Settings] a[href=?]", profile_notifications_path, "Notifications"
    get profile_notifications_path
    assert_response :success
    assert_select "#notifications [data-controller=push]", count: 0
    assert_select "#notifications .settings__row-text", /set up/
    assert_select "#notification_events input[type=checkbox][name='user[push_decisions]']"
    post profile_push_subscription_path, params: { push_subscription: { endpoint: PushTestHelper::ENDPOINT, **@keys } }, as: :json
    assert_response :not_found
  end

  test "this device is subscribed once, and unsubscribing leaves the person's other accounts alone" do
    2.times { post profile_push_subscription_path, params: { push_subscription: { endpoint: PushTestHelper::ENDPOINT, **@keys } }, as: :json }
    assert_response :created
    assert_equal [ PushTestHelper::ENDPOINT ], users(:mike_acme).push_subscriptions.pluck(:endpoint)
    elsewhere = subscribe(users(:amy_acme))

    delete profile_push_subscription_path, params: { endpoint: PushTestHelper::ENDPOINT }, as: :json

    assert_response :no_content
    assert_empty users(:mike_acme).push_subscriptions
    assert PushSubscription.exists?(elsewhere.id)
  end

  test "an address outside the browsers' push services is refused" do
    post profile_push_subscription_path, params: { push_subscription: { endpoint: "https://10.0.0.1/hook", **@keys } }, as: :json

    assert_response :unprocessable_content
    assert_empty PushSubscription.all
  end
end
