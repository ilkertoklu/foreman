class Profiles::MemoriesController < ApplicationController
  def destroy
    Current.user.memories.find(params[:id]).destroy
    redirect_back_or_to profile_assistant_path(anchor: "memories"), notice: "Forgot it. Future answers won’t use it."
  end
end
