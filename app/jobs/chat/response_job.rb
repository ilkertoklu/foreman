class Chat::ResponseJob < ApplicationJob
  queue_as :answers

  def perform(chat)
    chat.respond
    retry_job wait: 1.minute if chat.running?
  end
end
