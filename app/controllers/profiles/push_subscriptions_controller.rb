class Profiles::PushSubscriptionsController < ApplicationController
  before_action { head :not_found unless PushNotification.configured? }

  def create
    attributes = params.expect(push_subscription: %i[ endpoint p256dh_key auth_key ])
    subscription = Current.user.push_subscriptions.find_or_initialize_by(endpoint: attributes[:endpoint])

    if subscription.update(attributes.merge(session: Current.session, user_agent: request.user_agent.to_s.first(255)))
      head :created
    else
      head :unprocessable_content
    end
  end

  def destroy
    Current.user.push_subscriptions.where(endpoint: params.expect(:endpoint)).delete_all
    head :no_content
  end
end
