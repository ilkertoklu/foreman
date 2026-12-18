class Account::TeamsPlaces::ChannelsController < ApplicationController
  require_owner
  before_action :set_teams_place

  def new
    @teams_channels = Agent::TeamsChannels.new(Current.user).to_a
    @agents = @teams_place.shared_agents.pluck(:name, :id)
    @microsoft_connected = Current.user.connection_to("microsoft").present?
  end

  def create
    channel = @teams_place.channels.choose(channel_params[:channel], agent_id: channel_params[:agent_id])

    if channel.errors.none?
      redirect_to account_apps_path(anchor: "teams"), notice: "#{channel.agent.name} will answer in #{channel.name}."
    else
      redirect_to account_apps_path(anchor: "teams"), alert: "Choose a channel and an agent."
    end
  end

  def destroy
    channel = @teams_place.channels.find(params[:id])
    channel.destroy
    redirect_to account_apps_path(anchor: "teams"), notice: "#{channel.name} now gets answers from the same agent as the other channels."
  end

  private
    def set_teams_place
      @teams_place = Current.account.teams_place or raise ActiveRecord::RecordNotFound
    end

    def channel_params
      params.expect(channel: [ :channel, :agent_id ])
    end
end
