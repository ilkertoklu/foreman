class Chats::PermissionsController < ApplicationController
  include ChatScoped

  def update
    @chat.update!(permission_mode: chosen_mode)

    respond_to do |format|
      format.turbo_stream
      format.html { redirect_to @chat }
    end
  end

  private
    def chosen_mode
      params.expect(chat: [ :permission_mode ])[:permission_mode].presence_in(Chat.permission_modes_in(Current.account)) || "ask"
    end
end
