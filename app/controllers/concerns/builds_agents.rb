module BuildsAgents
  private
    def agent_params
      params.expect(agent: [ :name, :instructions, :model, :trigger, :trigger_choice, :frequency, :time_of_day, :day_of_week, :day_of_month, :interval_minutes,
        :delivery, :recipients, :project_id, :watch_query, :watch_channel, :watch_connection_id, :watch_tool,
        :watch_arguments_json, :watch_preset, :accepts_addresses, :web_search, :notify, connection_ids: [], watch_preset_inputs: Agent::WATCH_PRESET_INPUTS ])
    end

    def create_agent
      answering_in_teams? ? @agent.save_answering_in_teams : @agent.save
    end

    def form_choices
      Agent::FormChoices.new(Current.user, answering_in_teams: answering_in_teams?)
    end

    def answering_in_teams?
      Current.user.owner? && params[:answer_in_teams] == "1"
    end
end
