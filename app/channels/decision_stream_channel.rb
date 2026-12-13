class DecisionStreamChannel < Turbo::StreamsChannel
  def subscribed
    if (stream_name = verified_stream_name_from_params) && own_stream?(stream_name)
      @counts = stream_name.end_with?(":decisions")
      stream_from stream_name
    else
      reject
    end
  end

  def catch_up(data)
    if @counts
      transmit Decision.count_stream_for(@user) if data["shown"] != @user.decisions_waiting_count.to_s
    elsif data["shown"] != Decision::Queue.new(@user).version
      transmit Turbo::StreamsChannel.turbo_stream_refresh_tag
    end
  end

  private
    def own_stream?(stream_name)
      @user = GlobalID::Locator.locate(stream_name.rpartition(":").first, only: User)
      @user.in?(current_identity.users.active.not_guest)
    end
end
