class Decision::Snooze::ReturnJob < ApplicationJob
  def perform(snooze)
    snooze.announce_return
  end
end
