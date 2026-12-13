class Profiles::InstructionsController < ApplicationController
  include Autosave

  def update
    @user = Current.user

    autosave @user.update(params.expect(user: [ :instructions ])) do |saved|
      if saved
        redirect_to profile_assistant_path(anchor: "instructions"), notice: "Saved your instructions."
      else
        redirect_to profile_assistant_path(anchor: "instructions"), alert: @user.errors.full_messages.to_sentence
      end
    end
  end
end
