class Projects::DocumentTemplatesController < ApplicationController
  include ProjectScoped
  include ManagesDocumentTemplates

  private
    def set_owner
      @owner = @project.guidance_owner
    end

    def templates_location
      project_instructions_path(@project, anchor: "templates")
    end
end
