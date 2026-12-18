class Chats::PermissionsController < ApplicationController
  include ChatScoped

  def update
    @chat.update!(params.expect(chat: [ :permission_mode ]))

    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to @chat }
    end
  end
end
