class TeamsBot::ReceiveJob < ApplicationJob
  def perform(activity)
    TeamsBot.receive TeamsBot::Activity.new(activity)
  end
end
