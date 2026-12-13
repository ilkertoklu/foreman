class PushSubscriptions::RenewalsController < ActionController::API
  include InboundPosts

  wrap_parameters false
  limit_body_to 4.kilobytes

  def create
    PushSubscription.renew endpoint: params.expect(:old_endpoint), auth_key: params.expect(:old_auth_key),
      to: params.expect(push_subscription: %i[ endpoint p256dh_key auth_key ])
    head :no_content
  end
end
