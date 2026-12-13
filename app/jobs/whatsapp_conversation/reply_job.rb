class WhatsappConversation::ReplyJob < ApplicationJob
  include ActiveJob::Continuable

  retry_on Whatsapp::Error, wait: 30.seconds, attempts: 3

  def perform(conversation, from: nil)
    step :reply, start: 0 do |step|
      conversation.reply(from: from, sent: step.cursor) { step.advance! }
    end
  end
end
