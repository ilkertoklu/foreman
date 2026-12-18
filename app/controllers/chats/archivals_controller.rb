class Chats::ArchivalsController < ApplicationController
  include ChatScoped

  def create
    @chat.archive_by(Current.user)
    redirect_back_or_to @chat, notice: "Archived the chat. You can find it under Archive on the Chats page."
  end

  def destroy
    @chat.unarchive
    redirect_back_or_to @chat, notice: "Moved the chat out of the archive."
  end
end
