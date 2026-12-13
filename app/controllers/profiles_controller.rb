class ProfilesController < ApplicationController
  include Autosave

  allow_guests only: :show
  allow_guests writing: true, only: :update

  before_action :set_user

  def show
    render :guest_show if @user.guest?
  end

  def edit
  end

  def update
    autosave @user.update(params.expect(user: [ :name ])) do |saved|
      if saved
        redirect_to (@user.guest? ? profile_path : edit_profile_path), notice: "Saved your profile."
      else
        render (@user.guest? ? :guest_show : :edit), status: :unprocessable_content
      end
    end
  end

  private
    def set_user
      @user = Current.user
    end
end
