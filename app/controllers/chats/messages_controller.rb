class Chats::MessagesController < ApplicationController
  include ChatScoped, AnswerRateLimited

  def create
    if @chat.post(message_params[:content], files: message_params[:files], model: ChatModel.find_available(message_params[:model]),
        web_search: message_params[:web_search], effort: message_params[:thinking_effort])
      respond_to do |format|
        format.turbo_stream
        format.html { redirect_to @chat }
      end
    else
      @refused_content = message_params[:content].to_s
      respond_to do |format|
        format.turbo_stream { render status: :unprocessable_content }
        format.html { redirect_to @chat, alert: @chat.errors.full_messages.first }
      end
    end
  end

  private
    def message_params
      params.expect(message: [ :content, :model, :thinking_effort, :web_search, files: [] ])
    end
end
