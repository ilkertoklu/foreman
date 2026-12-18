class Chat::Wait
  def initialize(chat, viewer:)
    @chat, @viewer = chat, viewer
    @decisions = chat.undecided_tool_calls.order(:id).map { Decision.new(it, chat: chat) }
  end

  def yours?
    deciders.include?(@viewer)
  end

  def deciders
    @deciders ||= @decisions.any? ? @chat.deciders : [ @chat.creator ]
  end

  def connection?
    @decisions.any? && @decisions.all?(&:asked_to_connect?)
  end

  def question?
    @decisions.any? && @decisions.all?(&:asked_person?)
  end
end
