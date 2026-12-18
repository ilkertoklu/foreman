class Chats::DenialsController < ApplicationController
  include DecisionScoped

  def create
    if (tool_call = undecided_tool_call) && @chat.decide(tool_call, approved: false, reason: params[:reason], by: Current.user, question_id: params[:question_id])
      respond_to_decision tool_call
    else
      respond_to_decision notice: "Someone has already decided on this action."
    end
  end
end
