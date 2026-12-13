class Chat::TitleJob < ApplicationJob
  queue_as :answers

  def perform(chat)
    chat.generate_title
  end
end
