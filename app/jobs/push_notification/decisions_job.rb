class PushNotification::DecisionsJob < ApplicationJob
  def perform(user)
    PushNotification.remind_of_waiting_decisions(user)
  end
end
