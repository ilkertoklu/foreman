class Users::MembershipsController < ApplicationController
  require_owner

  def create
    guest = Current.account.guests.find(params[:user_id])
    guest.become_member
    redirect_to users_path, notice: "#{guest.name} is now a member, counts as a seat and sees the account’s projects."
  end
end
