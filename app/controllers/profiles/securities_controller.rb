class Profiles::SecuritiesController < ApplicationController
  def show
    @sessions = Current.identity.sessions.active.starting_with(Current.session)
  end
end
