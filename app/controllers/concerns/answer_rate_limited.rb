module AnswerRateLimited
  extend ActiveSupport::Concern

  included do
    rate_limit to: 20, within: 1.minute, only: :create, by: -> { Current.user.id }, name: "answers", scope: :answers,
      with: -> { redirect_back_or_to root_path, alert: "You’ve sent a lot of requests in a short time. Try again in a minute." }
  end
end
