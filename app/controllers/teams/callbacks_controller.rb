class Teams::CallbacksController < ApplicationController
  include OauthState

  disallow_account_scope

  def show
    owner = Current.identity.users.active.owner.find_by(account_id: session.delete(:teams_place_account_id))

    if owner.nil?
      redirect_to session_menu_url, alert: "We couldn’t find that request to add Teams. Try again."
    elsif !oauth_state_matches?(:teams_place_state)
      redirect_to apps_url(owner), alert: "The request to add Teams didn’t match. Try again."
    elsif params[:error].present? || params[:code].blank?
      redirect_to apps_url(owner), alert: "Teams wasn’t added. To add it, sign in as a Microsoft 365 admin and give permission."
    elsif owner.account.connect_teams(organization, by: owner)
      redirect_to apps_url(owner), notice: "Added Teams. Now choose who answers in each channel."
    else
      redirect_to apps_url(owner), alert: "#{organization.name} is connected to another Foreman account. Remove it there first."
    end
  rescue MicrosoftSignIn::Error => error
    redirect_to apps_url(owner), alert: "Teams wasn’t added: #{error.message}."
  end

  private
    def organization
      @organization ||= MicrosoftSignIn.new(redirect_uri: teams_place_callback_url(script_name: "")).organization_for(params[:code])
    end

    def apps_url(owner)
      account_apps_url(script_name: owner.account.slug, anchor: "teams")
    end
end
