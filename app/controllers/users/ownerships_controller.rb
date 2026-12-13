class Users::OwnershipsController < ApplicationController
  require_owner
  before_action :set_user

  def create
    @user.owner!
    redirect_to users_path, notice: "#{@user.name} is now an account owner."
  end

  def destroy
    if @user.demote_unless_last_owner
      redirect_to users_path, notice: "#{@user.name} is now a member."
    else
      redirect_to users_path, alert: "The account needs at least one owner. Make someone else an owner first."
    end
  end

  private
    def set_user
      @user = Current.account.members.find(params[:user_id])
    end
end
