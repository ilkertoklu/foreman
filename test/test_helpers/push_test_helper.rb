module PushTestHelper
  KEY = WebPush.generate_key
  SETTINGS = { "VAPID_PUBLIC_KEY" => KEY.public_key, "VAPID_PRIVATE_KEY" => KEY.private_key }
  ENDPOINT = "https://fcm.googleapis.com/fcm/send/device-1"

  class Service
    attr_reader :pushes, :refusals

    def initialize
      @pushes, @refusals = [], {}
    end

    def payload_send(message:, endpoint:, **options)
      if (error = refusals[endpoint])
        raise error.new(Struct.new(:body).new(""), URI(endpoint).host)
      end
      pushes << { endpoint: endpoint, payload: JSON.parse(message), **options }
    end
  end

  extend ActiveSupport::Concern

  included do
    setup do
      stub_env SETTINGS
      service = @push_service = Service.new
      @payload_send = WebPush.method(:payload_send)
      WebPush.define_singleton_method(:payload_send) { |**options| service.payload_send(**options) }
    end

    teardown do
      WebPush.define_singleton_method(:payload_send, @payload_send)
    end
  end

  def subscribe(user, endpoint: ENDPOINT, session: user.identity.sessions.create!)
    user.push_subscriptions.create!(endpoint: endpoint, session: session, p256dh_key: "BNcRdreALRFXTkOOUHK1EtK2wtaz5Ry4YfYCA_0QTpQtUbVlUls0VJXg7A8u-Ts1XbjhazAkj7I99e8QcYP7DkM", auth_key: "tBHItJI5svbpez7KI4CCXg")
  end

  def pushes
    @push_service.pushes
  end
end
