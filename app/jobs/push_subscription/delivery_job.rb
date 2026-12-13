class PushSubscription::DeliveryJob < ApplicationJob
  NETWORK_ERRORS = [ Net::OpenTimeout, Net::ReadTimeout, SocketError, Errno::ECONNREFUSED, Errno::ECONNRESET, OpenSSL::SSL::SSLError ]

  discard_on WebPush::ResponseError
  retry_on WebPush::TooManyRequests, WebPush::PushServiceError, *NETWORK_ERRORS, wait: :polynomially_longer, attempts: 3 do
  end

  def perform(subscription, payload)
    subscription.push(payload)
  end
end
