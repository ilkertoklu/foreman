class Profiles::ShortcutsController < ApplicationController
  include Autosave

  def update
    @user = Current.user

    autosave @user.update(params.expect(user: [ :single_key_shortcuts ])) do |saved|
      saved ? redirect_to(edit_profile_path(anchor: "preferences")) : render("profiles/edit", status: :unprocessable_content)
    end
  end
end
