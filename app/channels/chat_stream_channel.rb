class ChatStreamChannel < Turbo::StreamsChannel
  def subscribed
    if (stream_name = verified_stream_name_from_params) && (@reader = reader(stream_name))
      @personal = personal?(stream_name)
      stream_from stream_name
    else
      reject
    end
  end

  def catch_up
    transmit @chat.reload.current_state_for(@reader) unless @personal
  end

  private
    def reader(stream_name)
      chat_param, owner_param = stream_name.split(":messages")
      @chat = GlobalID::Locator.locate(chat_param, only: Chat)
      user = @chat && current_identity.users.active.find_by(account: @chat.account)

      if user.present? && @chat.accessible_to?(user) && meant_for?(user, owner_param.to_s.delete_prefix(":"))
        user
      end
    end

    def meant_for?(user, owner)
      if user.guest?
        owner == "guests"
      else
        owner.blank? || GlobalID::Locator.locate(owner) == user
      end
    end

    def personal?(stream_name)
      stream_name.split(":messages").second.present? && !stream_name.end_with?(":messages:guests")
    end
end
