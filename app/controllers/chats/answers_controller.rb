class Chats::AnswersController < ApplicationController
  include DecisionScoped

  def create
    tool_call = undecided_tool_call

    case tool_call && @chat.answer_on(tool_call, params, by: Current.user)
    when :answered
      respond_to_decision tool_call
    when :invalid
      respond_to_decision alert: Decision.new(tool_call, chat: @chat).asked_person? ? "Pick an option or write your answer." : "Your answer doesn’t fit this question. Check the fields and try again."
    else
      respond_to_decision notice: "Someone has already answered this question."
    end
  end
end
