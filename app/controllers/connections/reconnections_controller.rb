class Connections::ReconnectionsController < ApplicationController
  include ConnectionAuthorizing

  rate_limit to: 10, within: 1.minute, by: -> { Current.user.id },
    with: -> { redirect_to connections_path, alert: "That’s too many tries. Try again in a minute." }
  before_action :set_connection

  def create
    if @connection.uses_oauth?
      send_to_authorize @connection, then_to: url_from(params[:return_to])
    elsif @connection.check_health
      redirect_to url_from(params[:return_to]) || connections_path, notice: "#{@connection.display_name} is working again."
    else
      redirect_to connections_path, alert: "#{@connection.failure}. Remove the connection and add it again with a new token."
    end
  end

  private
    def set_connection
      @connection = Current.user.connections.connected.find(params[:connection_id])
    end
end
