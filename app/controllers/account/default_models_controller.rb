class Account::DefaultModelsController < ApplicationController
  include Autosave

  require_owner

  def update
    @account = Current.account
    @models = ChatModel.recommended_first
    @server_model = ChatModel.server_default

    saved = @account.update(params.expect(account: [ :default_model ]))
    @account.restore_attributes [ :default_model ] unless saved

    autosave saved do
      if saved
        redirect_to profile_assistant_path(anchor: "default_model"), notice: "New chats will start with this model."
      else
        redirect_to profile_assistant_path(anchor: "default_model"), alert: @account.errors.full_messages.to_sentence
      end
    end
  end
end
