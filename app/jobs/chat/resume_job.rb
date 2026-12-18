class Chat::ResumeJob < Chat::ResponseJob
  limits_concurrency key: ->(chat) { chat }, duration: Chat::STALLED_AFTER * 2, on_conflict: :discard
end
