class Connections::CallbacksController < ApplicationController
  include ConnectionAuthorizing, RecipeInProgress

  disallow_account_scope

  def show
    connection = connection_coming_back_from_authorization

    if params[:error].present?
      connection.destroy if connection.pending?
      forget_recipe_in_progress
      redirect_to after_connecting(connection), alert: "Connecting #{connection.display_name} was canceled."
    else
      connection.authorize(request.query_parameters)
      redirect_to after_connecting(connection), notice: "#{connection.display_name} is connected."
    end
  rescue ActiveRecord::RecordNotFound
    redirect_to session_menu_url, alert: "We couldn’t find that connection request. Try again."
  rescue RubyLLM::Error, Faraday::Error => error
    if connection.reload.connected?
      redirect_to after_connecting(connection), notice: "#{connection.display_name} is connected."
    else
      forget_recipe_in_progress
      redirect_to after_connecting(connection), alert: connection_failure(connection, error)
    end
  end

  private
    def connection_failure(connection, error)
      if explained_for_people?(error)
        "#{connection.display_name} couldn’t connect: #{error.message}."
      else
        "#{connection.display_name} couldn’t connect. Try connecting again."
      end
    end

    def explained_for_people?(error)
      error.is_a?(Integration::Microsoft::Error)
    end
end
