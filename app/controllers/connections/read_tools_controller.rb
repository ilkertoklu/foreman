class Connections::ReadToolsController < ApplicationController
  def index
    @connection = Current.user.available_connections.find(params[:connection_id])
    @tools = @connection.read_tools
  rescue *Upstream::FAILURES
    @tools = nil
  end
end
