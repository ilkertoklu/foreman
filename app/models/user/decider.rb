module User::Decider
  extend ActiveSupport::Concern

  def runs_awaiting_approval
    accessible_chats.runs.where.not(agent_id: nil)
      .where(id: Message.where(id: pending_decisions.reorder(nil).select(:message_id)).select(:chat_id)).includes(:agent).recent
  end

  def waited_on_by?(agent)
    runs_awaiting_approval.exists?(agent_id: agent.id)
  end

  def waiting_agent_ids
    runs_awaiting_approval.pluck(:agent_id).to_set
  end

  def waiting_chat_ids
    Message.where(id: pending_decisions.reorder(nil).select(:message_id)).distinct.pluck(:chat_id).to_set
  end

  def pending_decision_counts_by_project
    Chat.joins(:tool_calls).left_joins(:agent).where(ruby_llm_tool_calls: { id: pending_decisions.reorder(nil).select(:id) })
      .group(Arel.sql("COALESCE(chats.project_id, agents.project_id)")).count
  end

  def decidable_chats
    Chat.with_agent_deciders.where(agent: Agent.with_decider(self)).or(Chat.where(creator: self).and(Chat.with_agent_deciders.invert_where))
  end

  def pending_decisions
    Decision.undecided_tool_calls.where(message: Message.where(chat: decidable_chats.waiting_for_approval)).order(:created_at, :id)
  end

  def decisions_waiting_count
    Decision::Queue.new(self).now_count
  end

  def decides_in?(chat)
    chat.deciders.include?(self)
  end
end
