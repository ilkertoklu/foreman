class Decision::Verdict < ApplicationRecord
  self.table_name = "decision_verdicts"

  belongs_to :tool_call, class_name: "RubyLLM::ActiveRecord::ToolCall"
  belongs_to :creator, class_name: "User", optional: true
end
