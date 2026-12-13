class Account::TeamsPlacesController < ApplicationController
  include Autosave, OauthState

  require_owner
  before_action :set_teams_place, only: %i[ update destroy ]

  def create
    if TeamsBot.available?
      session[:teams_place_account_id] = Current.account.id
      redirect_to admin_sign_in_url, allow_other_host: true
    else
      redirect_to account_apps_path, alert: "Teams isn’t set up on this server yet."
    end
  end

  def update
    autosave save_teams_place do |saved|
      if saved
        redirect_to account_apps_path(anchor: "teams"), notice: "Saved the Teams settings."
      else
        redirect_to account_apps_path(anchor: "teams"), alert: @teams_place.errors.full_messages.to_sentence
      end
    end
  end

  def destroy
    @teams_place.destroy
    redirect_to account_apps_path, notice: "Removed Teams. Nobody answers in its channels anymore."
  end

  private
    def admin_sign_in_url
      MicrosoftSignIn.new(redirect_uri: teams_place_callback_url(script_name: "")).authorization_url(state: start_oauth(:teams_place_state), prompt: "admin_consent")
    end

    def teams_place_params
      params.expect(teams_place: [ :agent_id, :answers_other_companies ])
    end

    def save_teams_place
      if teams_place_params.key?(:agent_id)
        @teams_place.answer_with(chosen_agent, teams_place_params.except(:agent_id))
      else
        @teams_place.update(teams_place_params)
      end
    end

    def chosen_agent
      Current.account.agents.find_by(id: teams_place_params[:agent_id])
    end

    def set_teams_place
      @teams_place = Current.account.teams_place or raise ActiveRecord::RecordNotFound
    end
end
