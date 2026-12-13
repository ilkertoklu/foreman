class Users::InvitationsController < ApplicationController
  include InvitesByEmail

  def create
    Current.account.invite(@identities, by: Current.user)
    redirect_to users_path, notice: "We sent an invitation to #{@identities.map(&:email_address).to_sentence}."
  end
end
