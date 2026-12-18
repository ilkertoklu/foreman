class PushSubscription < ApplicationRecord
  SERVICE_HOST = /\A(fcm\.googleapis\.com|web\.push\.apple\.com|[a-z0-9-]+\.push\.services\.mozilla\.com|[a-z0-9.-]+\.notify\.windows\.com)\z/
  KEY_FORMAT = /\A[A-Za-z0-9_-]+={0,2}\z/
  TTL = 1.day

  belongs_to :user
  belongs_to :session

  validates :endpoint, presence: true, length: { maximum: 1_000 }
  validates :p256dh_key, :auth_key, format: { with: KEY_FORMAT }, length: { maximum: 200 }
  validate :endpoint_at_a_push_service

  def self.subscribe(attributes)
    create_or_find_by(endpoint: attributes[:endpoint]) { it.assign_attributes(attributes) }.update(attributes)
  end

  def self.renew(endpoint:, auth_key:, to:)
    where(endpoint: endpoint, auth_key: auth_key).find_each do |subscription|
      subscription.update(to)
    rescue ActiveRecord::RecordNotUnique
      subscription.delete
    end
  end

  def push(payload)
    WebPush.payload_send message: payload.to_json, endpoint: endpoint, p256dh: p256dh_key, auth: auth_key,
      vapid: PushNotification.vapid, ttl: TTL.to_i, urgency: "high"
  rescue WebPush::ExpiredSubscription, WebPush::InvalidSubscription
    self.class.where(endpoint: endpoint).delete_all
  end

  private
    def endpoint_at_a_push_service
      uri = URI.parse(endpoint.to_s)
      errors.add :endpoint, :invalid unless uri.is_a?(URI::HTTPS) && uri.host.to_s.match?(SERVICE_HOST)
    rescue URI::InvalidURIError
      errors.add :endpoint, :invalid
    end
end
