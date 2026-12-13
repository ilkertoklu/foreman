class Profiles::ThemesController < ApplicationController
  allow_guests writing: true, only: :update

  def update
    if (theme = params[:theme].presence_in(%w[ light dark ]))
      cookies.permanent[:theme] = theme
    else
      cookies.delete :theme
    end

    redirect_to Current.user.guest? ? profile_path(anchor: "appearance") : edit_profile_path(anchor: "appearance")
  end
end
