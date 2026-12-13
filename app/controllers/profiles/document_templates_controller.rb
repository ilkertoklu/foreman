class Profiles::DocumentTemplatesController < ApplicationController
  include ManagesDocumentTemplates

  private
    def set_owner
      @owner = Current.user
    end

    def templates_location
      profile_assistant_path(anchor: "templates")
    end
end
