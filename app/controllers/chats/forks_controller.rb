class Chats::ForksController < ApplicationController
  include ChatScoped, AnswerRateLimited

  allow_readers

  def create
    answer = @chat.messages.answers.find(params[:message_id])

    if (fork = @chat.fork_for(Current.user, from: answer))
      redirect_to fork
    else
      redirect_to @chat, alert: "You can’t ask this again with your own sources."
    end
  end
end
