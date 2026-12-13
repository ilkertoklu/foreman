class Profiles::OtherSessionsController < ApplicationController
  def destroy
    Current.identity.sessions.where.not(id: Current.session.id).destroy_all
    redirect_to profile_security_path, notice: "Signed out of your other devices."
  end
end
