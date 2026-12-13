class Profiles::SessionsController < ApplicationController
  def destroy
    Current.identity.sessions.where.not(id: Current.session.id).find(params[:id]).destroy
    redirect_to profile_security_path, notice: "Signed out that device."
  end
end
