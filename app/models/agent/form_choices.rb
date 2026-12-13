class Agent::FormChoices
  def initialize(user, answering_in_teams: false)
    @user, @answering_in_teams = user, answering_in_teams
  end

  def projects
    @projects ||= @user.visible_projects.alphabetically.pluck(:name, :id)
  end

  def watchable_connections
    @watchable_connections ||= @user.available_connections.alphabetically.to_a
  end

  def tools
    @tools ||= @user.connections.connected.alphabetically.to_a
  end

  def tools_to_connect
    @user.unconnected_integrations.reject { |integration| tools.any? { it.integration_key == integration.key } }
  end

  def model_picker
    @model_picker ||= ChatModel.picker_for(@user).then { it if it.all.any? }
  end

  def teams_channels
    @teams_channels ||= Agent::TeamsChannels.new(@user).to_a
  end

  def teams_place
    @user.account.teams_place if @user.owner?
  end

  def answering_in_teams?
    @answering_in_teams
  end
end
