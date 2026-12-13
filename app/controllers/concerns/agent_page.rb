module AgentPage
  private
    def prepare_agent_page
      @timelines = Chat::Timeline.for(@runs) if @runs
      @waiting_on_you = Current.user.runs_awaiting_approval.exists?(agent_id: @agent.id)
      @web_search = params.dig(:chat, :web_search) == "1"
      @successors = @agent.creator.teammates.alphabetically if Current.user.owner?
    end
end
