class Chats::Messages::FeedbacksController < ApplicationController
  include ChatScoped

  allow_readers
  before_action :set_message

  def create
    @message.rate params.expect(feedback: [ :rating ])[:rating], by: Current.user
    respond
  end

  def destroy
    @message.unrate by: Current.user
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
