class Chats::GuestSharesController < ApplicationController
  include ChatScoped

  def create
    if @chat.show_to_guests
      redirect_back_or_to @chat, notice: "Guests of #{@chat.project.name} can now see this chat. They can only read the replies."
    else
      redirect_back_or_to @chat, alert: @chat.errors.full_messages.to_sentence
    end
  end

  def destroy
    @chat.hide_from_guests
    redirect_back_or_to @chat, notice: "Guests can no longer see this chat."
  end
end
