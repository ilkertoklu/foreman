module ChatScoped
  extend ActiveSupport::Concern

  included do
    before_action :set_chat
  end

  class_methods do
    def allow_readers
      skip_before_action :set_chat
      before_action -> { @chat = Current.user.accessible_chats.find(params[:chat_id]) }
    end
  end

  private
    def set_chat
      @chat = Current.user.chats.find(params[:chat_id])
    end
end
