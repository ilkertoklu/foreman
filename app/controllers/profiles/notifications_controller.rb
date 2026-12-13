class Profiles::NotificationsController < ApplicationController
  include Autosave

  before_action :set_user

  def show
  end

  def update
    autosave @user.update(params.expect(user: %i[ push_decisions push_chat_finished push_run_failed ])) do |saved|
      saved ? redirect_to(profile_notifications_path) : render(:show, status: :unprocessable_content)
    end
  end

  private
    def set_user
      @user = Current.user
      @push_endpoints = @user.push_subscriptions.pluck(:endpoint)
    end
end
