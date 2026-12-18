class Chats::PinsController < ApplicationController
  include ChatScoped

  def create
    @chat.pin_by(Current.user)
    redirect_back_or_to @chat, notice: "Pinned the chat."
  end

  def destroy
    @chat.unpin
    redirect_back_or_to @chat, notice: "Unpinned the chat."
  end
end
