class Account::DocumentTemplatesController < ApplicationController
  include ManagesDocumentTemplates

  private
    def set_owner
      @owner = Current.account
    end

    def templates_location
      profile_assistant_path(anchor: "account_defaults")
    end
end
