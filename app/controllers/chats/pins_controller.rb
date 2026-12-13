class Chats::PinsController < ApplicationController
  include ChatScoped

  def create
    @chat.pin
    redirect_back_or_to @chat, notice: "Pinned the chat."
  end

  def destroy
    @chat.unpin
    redirect_back_or_to @chat, notice: "Unpinned the chat."
  end
end
