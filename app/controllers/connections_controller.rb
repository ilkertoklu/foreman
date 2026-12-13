class ConnectionsController < ApplicationController
  include ConnectionAuthorizing

  rate_limit to: 10, within: 1.minute, only: :create, by: -> { Current.user.id }, name: "by_user", with: -> { refuse_too_many_attempts }
  rate_limit to: 20, within: 1.minute, only: :create, name: "by_ip", with: -> { refuse_too_many_attempts }
  before_action :set_integration, only: :create
  before_action :set_connections, only: %i[ index create ]
  before_action :set_connection, only: :destroy

  def index
    show_the_form_asked_for
  end

  def create
    @connection = Current.user.connections.new(connection_params)

    if !@connection.save
      show_the_form_asked_for
      render :index, status: :unprocessable_content
    elsif @connection.uses_oauth?
      send_to_authorize @connection, then_to: url_from(params[:return_to])
    elsif @connection.verify
      redirect_to connections_path, notice: "#{@connection.display_name} is connected."
    else
      @connection.destroy
      show_the_form_asked_for
      render :index, status: :unprocessable_content
    end
  end

  def destroy
    @connection.destroy
    redirect_to connections_path, notice: "#{@connection.display_name} was disconnected."
  end

  private
    def set_integration
      @integration = Integration.find(params[:integration])
    end

    def set_connections
      @servers, @accounts = Current.user.connections.connected.alphabetically.partition(&:custom?)
    end

    def show_the_form_asked_for
      @failed = @connection if @connection&.errors&.any?
      @opened_service = params[:service]
      @adding_server = params[:form] == "mcp_server" || @failed&.custom?
    end

    def set_connection
      @connection = Current.user.connections.find(params[:id])
    end

    def connection_params
      params.fetch(:connection, {}).permit(:name, :url, :access_token).merge(integration_key: @integration.key)
    end

    def refuse_too_many_attempts
      redirect_to connections_path, alert: "That’s too many tries at connecting. Try again in a minute."
    end
end
