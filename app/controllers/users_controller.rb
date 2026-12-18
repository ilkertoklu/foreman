class UsersController < ApplicationController
  allow_guests writing: true, only: :destroy

  def index
    @users = Current.account.members.includes(identity: :sessions).alphabetically
    @guests = Current.account.guests.includes(:invited_projects, identity: :sessions).alphabetically
    @projects = Current.user.visible_projects.includes(:account, :creator, :accesses).alphabetically
    @guest_projects = Current.account.projects.excluding_hq.alphabetically.to_a
  end

  def destroy
    user = Current.account.users.active.find(params[:id])
    raise Authorization::Forbidden unless user.removable_by?(Current.user)

    user.deactivate(by: Current.user)

    if user == Current.user
      redirect_to session_menu_url(script_name: ""), notice: "You’ve left #{Current.account.name}."
    elsif user.guest?
      redirect_to users_path, notice: "#{user.name} is removed from the account and can no longer see the chats shared with them."
    else
      redirect_to users_path, notice: "Removed #{user.name} from the account, paused their agents and renewed the join link."
    end
  end
end
