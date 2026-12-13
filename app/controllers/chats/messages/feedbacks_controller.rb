class Chats::Messages::FeedbacksController < ApplicationController
  include ChatScoped

  allow_readers
  before_action :set_message

  def create
    feedback = @message.feedbacks.find_or_initialize_by(user: Current.user)
    feedback.update!(params.expect(feedback: [ :rating ]))
    respond
  end

  def destroy
    @message.feedbacks.where(user: Current.user).delete_all
    respond
  end

  private
    def set_message
      @message = @chat.messages.answers.find(params[:message_id])
    end

    def respond
      respond_to do |format|
        format.turbo_stream
        format.html { redirect_to chat_path(@message.chat, anchor: helpers.dom_id(@message)) }
      end
    end
end
