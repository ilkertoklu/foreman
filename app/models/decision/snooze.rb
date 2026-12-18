class Decision::Snooze < ApplicationRecord
  self.table_name = "decision_snoozes"

  DURATION = 1.hour

  belongs_to :user
  belongs_to :tool_call, class_name: "RubyLLM::ActiveRecord::ToolCall"

  scope :active, -> { where.not(snoozed_until: ..Time.current) }

  after_save_commit :announce_return_later

  def announce_return
    Decision.broadcast_to(user) if over?
  end

  private
    def announce_return_later
      ReturnJob.set(wait_until: snoozed_until).perform_later(self)
    end

    def over?
      snoozed_until <= Time.current
    end
end
