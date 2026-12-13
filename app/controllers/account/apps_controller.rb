class Account::AppsController < ApplicationController
  require_owner

  def show
    @teams_place = Current.account.teams_place
    @channels = @teams_place.channels.includes(:agent).alphabetically.to_a if @teams_place
  end
end
