class Chat::OrphanedRunsJob < ApplicationJob
  def perform
    Chat.destroy_orphaned_runs
  end
end
