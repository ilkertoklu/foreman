class Chats::PreviewsController < ApplicationController
  include ChatScoped

  allow_readers

  def show
    response.headers["Cache-Control"] = "no-store"
    render json: preview
  end

  private
    def preview
      if @chat.run? && @chat.failed?
        { title: "#{@chat.agent&.name || @chat.display_title} couldn’t run", body: @chat.reply_error.presence || "The run couldn’t finish." }
      elsif @chat.failed?
        { title: @chat.display_title, body: @chat.reply_error.presence || "Couldn’t get a reply." }
      else
        { title: @chat.display_title, body: @chat.messages.answers.with_content.last&.excerpt_for(Current.user).presence || "The reply is ready." }
      end
    end
end
