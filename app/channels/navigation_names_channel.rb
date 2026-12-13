class NavigationNamesChannel < Turbo::StreamsChannel
  def subscribed
    if (stream_name = verified_stream_name_from_params) && own_stream?(stream_name)
      stream_from stream_name
    else
      reject
    end
  end

  def catch_up(data)
    @user.reload
    transmit @user.navigation_names_stream if data["shown"] != @user.navigation_names_version
  end

  private
    def own_stream?(stream_name)
      user_param, _, suffix = stream_name.rpartition(":")
      @user = GlobalID::Locator.locate(user_param, only: User) if suffix == "navigation_names"
      @user.in?(current_identity.users.active)
    end
end
