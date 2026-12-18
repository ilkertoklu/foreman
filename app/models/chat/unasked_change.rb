class Chat::UnaskedChange < ApplicationRecord
  belongs_to :tool_call, class_name: "RubyLLM::ActiveRecord::ToolCall"
end
