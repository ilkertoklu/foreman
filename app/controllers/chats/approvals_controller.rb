class Chats::ApprovalsController < ApplicationController
  include DecisionScoped

  def create
    tool_call = undecided_tool_call

    if tool_call && whole_chat_approval_not_offered?(tool_call)
      head :forbidden
    elsif tool_call && @chat.decide(tool_call, approved: true, in_chat: in_chat?, by: Current.user, draft: params[:draft])
      respond_to_decision tool_call
    else
      respond_to_decision notice: "Someone has already decided on this action."
    end
  end

  private
    def whole_chat_approval_not_offered?(tool_call)
      in_chat? && !@chat.allowable_in_chat?(Decision.new(tool_call, chat: @chat), by: Current.user)
    end

    def in_chat?
      params[:in_chat] == "1"
    end
end
