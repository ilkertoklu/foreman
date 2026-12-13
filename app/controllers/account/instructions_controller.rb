class Account::InstructionsController < ApplicationController
  include Autosave

  require_owner

  def update
    @account = Current.account

    autosave @account.update(params.expect(account: [ :instructions ])) do |saved|
      if saved
        redirect_to profile_assistant_path(anchor: "instructions"), notice: "Saved the account’s instructions."
      else
        redirect_to profile_assistant_path(anchor: "instructions"), alert: @account.errors.full_messages.to_sentence
      end
    end
  end
end
