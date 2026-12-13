module ManagesDocumentTemplates
  extend ActiveSupport::Concern

  included do
    before_action :set_owner, :ensure_editable
    before_action :set_template, only: :destroy
  end

  def create
    template = DocumentTemplate.upload(@owner, params[:file])

    if template.persisted?
      redirect_to templates_location, notice: "Saved #{template.name}. New #{template.kind_name} files will use this template."
    else
      redirect_to templates_location, alert: template.errors.full_messages.to_sentence
    end
  end

  def destroy
    @template.destroy
    redirect_to templates_location, notice: "#{@template.name} was removed."
  end

  private
    def ensure_editable
      raise Authorization::Forbidden unless @owner.templates_editable_by?(Current.user)
    end

    def set_template
      @template = @owner.document_templates.find(params[:id])
    end
end
