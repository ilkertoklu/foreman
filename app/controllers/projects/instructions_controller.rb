class Projects::InstructionsController < ApplicationController
  include Autosave, ProjectScoped

  before_action :ensure_manageable, only: :update

  def show
    @templates = @project.guidance_owner.document_templates.listed.index_by(&:kind)
  end

  def update
    autosave @project.update(params.expect(project: [ :instructions ])) do |saved|
      if saved
        redirect_to project_instructions_path(@project), notice: "Saved the instructions for #{@project.name}."
      else
        redirect_to project_instructions_path(@project), alert: @project.errors.full_messages.to_sentence
      end
    end
  end
end
