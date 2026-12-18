require "test_helper"

class PushSubscriptionTest < ActiveSupport::TestCase
  include PushTestHelper

  test "only a browser push service's address is taken" do
    user = users(:amy_acme)

    assert subscribe(user, endpoint: "https://updates.push.services.mozilla.com/wpush/v2/abc").persisted?
    assert subscribe(user, endpoint: "https://web.push.apple.com/QGx").persisted?
    %w[ http://fcm.googleapis.com/fcm/send/x https://169.254.169.254/latest https://fcm.googleapis.com.evil.example/x ].each do |endpoint|
      assert_raises(ActiveRecord::RecordInvalid) { subscribe(user, endpoint: endpoint) }
    end
  end

  test "a device subscribed from two pages at once is subscribed once" do
    user, session = users(:amy_acme), identities(:amy).sessions.create!
    subscribed_from_the_other_page = -> { subscribe(user, session: session) }

    racing(subscribed_from_the_other_page) do
      assert user.push_subscriptions.subscribe(endpoint: PushTestHelper::ENDPOINT, p256dh_key: "BNcRdreALRFXTkOOUHK1EtK2wtaz5Ry4YfYCA_0QTpQtUbVlUls0VJXg7A8u-Ts1XbjhazAkj7I99e8QcYP7DkM",
        auth_key: "sGZ0SNIv7v4N2JZsTVCrgQ", session: session)
    end

    assert_equal "sGZ0SNIv7v4N2JZsTVCrgQ", user.push_subscriptions.reload.sole.auth_key
  end

  test "an address its service says is gone is dropped from every account" do
    subscription = subscribe(users(:amy_acme))
    subscribe(users(:zoe_globex))
    @push_service.refusals[PushTestHelper::ENDPOINT] = WebPush::ExpiredSubscription

    subscription.push(account: "Acme", event: "decisions", path: "/1/decisions")

    assert_not PushSubscription.exists?(endpoint: PushTestHelper::ENDPOINT)
  end

  test "a push goes out signed with the keys and lives a day" do
    subscribe(users(:amy_acme)).push(account: "Acme", event: "decisions", path: "/1/decisions")

    push = pushes.sole
    assert_equal PushTestHelper::KEY.public_key, push[:vapid][:public_key]
    assert_equal 1.day.to_i, push[:ttl]
  end

  test "a device stops hearing once its session ends, by signing out there or being signed out from elsewhere" do
    subscription = subscribe(users(:amy_acme))
    kept = subscribe(users(:amy_acme), endpoint: "https://web.push.apple.com/QGx")

    subscription.session.destroy

    assert_not PushSubscription.exists?(subscription.id)
    assert PushSubscription.exists?(kept.id)
  end

  test "a person removed from the account hears nothing more from it" do
    user = users(:mike_acme)
    subscribe(user)

    user.deactivate

    assert_empty user.push_subscriptions
  end

  test "a renewed address replaces the old one only for whoever holds the old one's secret" do
    old = subscribe(users(:amy_acme))
    renewed = { endpoint: "https://fcm.googleapis.com/fcm/send/device-1b", p256dh_key: old.p256dh_key, auth_key: "bmV3LWF1dGg" }

    PushSubscription.renew(endpoint: old.endpoint, auth_key: "d3Jvbmc", to: renewed)
    assert_equal PushTestHelper::ENDPOINT, old.reload.endpoint

    PushSubscription.renew(endpoint: old.endpoint, auth_key: old.auth_key, to: renewed.merge(endpoint: "https://10.0.0.1/hook"))
    assert_equal PushTestHelper::ENDPOINT, old.reload.endpoint

    PushSubscription.renew(endpoint: old.endpoint, auth_key: old.auth_key, to: renewed)
    assert_equal [ renewed[:endpoint], "bmV3LWF1dGg" ], old.reload.values_at(:endpoint, :auth_key)
  end
end
