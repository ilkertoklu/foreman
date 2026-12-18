class Decision::Request < ApplicationRecord
  self.table_name = "decision_requests"

  belongs_to :tool_call, class_name: "RubyLLM::ActiveRecord::ToolCall"
end
