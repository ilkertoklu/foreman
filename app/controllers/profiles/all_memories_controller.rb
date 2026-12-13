class Profiles::AllMemoriesController < ApplicationController
  def destroy
    Current.user.memories.delete_all
    redirect_back_or_to profile_assistant_path(anchor: "memories"), notice: "Cleared your memory. Future answers won’t use any of it."
  end
end
