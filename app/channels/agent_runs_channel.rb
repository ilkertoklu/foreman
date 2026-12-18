class AgentRunsChannel < Turbo::StreamsChannel
  def subscribed
    if (stream_name = verified_stream_name_from_params) && follower?(stream_name)
      stream_from stream_name
    else
      reject
    end
  end

  def catch_up
    sent_at = SendOrder.now
    transmit @agent.run_list_stream(Paginated.page(@agent.runs, params[:page]).first, viewer: @follower, sent_at: sent_at) +
      @agent.titles_stream(viewer: @follower, sent_at: sent_at)
  end

  private
    def follower?(stream_name)
      agent_param, suffix, follower_param = stream_name.split(":")
      @agent = GlobalID::Locator.locate(agent_param, only: Agent) if suffix == "runs" && follower_param
      @follower = current_identity.users.active.not_guest.find_by(account: @agent.account) if @agent
      @follower.present? && GlobalID::Locator.locate(follower_param, only: User) == @follower && @agent.runs_visible_to?(@follower)
    end
end
