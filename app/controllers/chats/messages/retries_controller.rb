class Chats::Messages::RetriesController < ApplicationController
  include ChatScoped, AnswerRateLimited

  def create
    if @chat.ask_again(@chat.messages.questions_and_answers.find(params[:message_id]), model: ChatModel.find_available(params[:model]))
      redirect_to @chat
    else
      redirect_to @chat, alert: "You can ask again once the previous reply is done."
    end
  end
end
