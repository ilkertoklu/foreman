class Chats::QueuedMessagesController < ApplicationController
  include ChatScoped

  def destroy
    @chat.withdraw_queued(params[:id], by: Current.user)

    respond_to do |format|
      format.turbo_stream { render turbo_stream: @chat.queue_stream_for(Current.user) }
      format.html { redirect_to @chat, status: :see_other }
    end
  end
end
