class Profiles::PhonesController < ApplicationController
  before_action { head :not_found unless Whatsapp.configured? }

  def create
    (Current.user.phone || Current.user.build_phone).start_linking
    redirect_to connections_path(anchor: "whatsapp")
  end

  def destroy
    Current.user.phone&.destroy
    redirect_to connections_path, notice: "Unlinked your WhatsApp number. Foreman won’t answer messages from it anymore."
  end
end
