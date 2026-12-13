class Chat::Wait
  def initialize(chat, viewer:)
    @chat, @viewer = chat, viewer
    @calls = chat.undecided_tool_calls.order(:id).to_a
  end

  def yours?
    deciders.include?(@viewer)
  end

  def deciders
    @deciders ||= @calls.any? ? @chat.deciders : [ @chat.creator ]
  end

  def connection?
    @calls.any? && @calls.all?(&:asked_to_connect?)
  end

  def question?
    @calls.any? && @calls.all?(&:asked_person?)
  end
end
