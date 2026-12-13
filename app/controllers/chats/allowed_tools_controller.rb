class Chats::AllowedToolsController < ApplicationController
  include ChatScoped

  def destroy
    @chat.update!(allowed_tool_names: [])

    respond_to do |format|
      format.turbo_stream { render "chats/permissions/update" }
      format.html { redirect_to @chat }
    end
  end
end
