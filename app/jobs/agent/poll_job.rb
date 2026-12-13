class Agent::PollJob < ApplicationJob
  limits_concurrency key: ->(agent) { agent }, duration: Agent::LONGEST_POLL
  retry_on Agent::WatchFailed, Integration::Microsoft::Error, *Upstream::FAILURES, wait: :polynomially_longer, attempts: 7 do |job|
    job.arguments.first.schedule_next_poll
  end

  after_enqueue { arguments.first.hold_poll_until scheduled_at if scheduled_at }

  def perform(agent)
    agent.poll
  end
end
