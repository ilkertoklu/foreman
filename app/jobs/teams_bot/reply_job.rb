class TeamsBot::ReplyJob < ApplicationJob
  retry_on TeamsBot::Error, wait: 10.seconds, attempts: 3

  def perform(conversation, from: nil)
    conversation.reply from: from
  end
end
