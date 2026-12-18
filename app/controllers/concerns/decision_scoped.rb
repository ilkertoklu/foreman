module DecisionScoped
  extend ActiveSupport::Concern

  class NotDecider < StandardError; end

  included do
    before_action :set_chat
    rescue_from NotDecider, with: :not_decider
  end

  private
    def set_chat
      @chat = Current.user.decidable_chats.find_by(id: params[:chat_id]) || raise(NotDecider)
    end

    def undecided_tool_call
      tool_call = @chat.undecided_tool_calls.find_by(id: params[:tool_call_id])

      if tool_call && Current.user.decides_in?(@chat)
        tool_call
      elsif tool_call || chat_hidden_from_decider?
        raise NotDecider
      end
    end

    def chat_hidden_from_decider?
      !@chat.accessible_to?(Current.user)
    end

    def respond_to_decision(decided = nil, **toast)
      if request.format.turbo_stream? && deciding_on_the_chat_page?
        render "chats/decided", locals: { message: decided&.message, toast: toast }
      else
        redirect_back_or_to @chat, **toast
      end
    end

    def deciding_on_the_chat_page?
      URI(request.referer.to_s).path == chat_path(@chat)
    end

    def not_decider
      if request.format.html?
        redirect_back_or_to decisions_path, alert: "This decision is no longer waiting for you."
      else
        head :not_found
      end
    end
end
