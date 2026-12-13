class Chat::ServerQuestion
  DECLINED = "The person closed the server’s question without answering."

  attr_reader :tool_call, :chat

  def initialize(tool_call, chat: tool_call.message.chat)
    @tool_call, @chat = tool_call, chat
  end

  def question
    @question ||= chat.pending_questions.find { !it.approval? && it.tool_call.id == tool_call.tool_call_id }
  end

  delegate :message, :url, :url?, :fields, to: :question, allow_nil: true

  def choices
    field = fields.sole if fields&.one?
    if field&.type == "boolean" then { true => "Yes", false => "No" }
    elsif field&.choices && field.type != "array" then field.choice_titles
    end
  end

  def field
    fields.sole if choices
  end

  def text
    message.to_s.squish.presence || "The server needs some details from you"
  end

  def answer(values, question_id:, by:)
    chat.answer_question(tool_call, values, question_id: question_id, by: by)
  end
end
