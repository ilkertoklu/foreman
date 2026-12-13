module MemoriesHelper
  def memories_remembered_in(message, by:)
    if by && (ids = message.source_call_ids).any?
      ((@memories_by_chat ||= {})[message.chat_id] ||= message.chat.memories.chronologically.to_a).select { it.user_id == by.id && ids.include?(it.tool_call_id) }
    else
      []
    end
  end
end
