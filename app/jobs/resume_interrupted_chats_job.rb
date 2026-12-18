class ResumeInterruptedChatsJob < ApplicationJob
  def perform(boot: false)
    Chat.interrupted.find_each { |chat| Chat::ResponseJob.perform_later(chat) }
    ActiveJob.perform_all_later(Chat.stalled.map { Chat::ResumeJob.new(it) })
    expiry = Chat.where(claimed_until: Time.current..).maximum(:claimed_until) if boot
    self.class.set(wait_until: expiry + 1.second).perform_later if expiry
  end
end
