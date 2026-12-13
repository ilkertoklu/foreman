module ProjectScoped
  extend ActiveSupport::Concern

  included do
    before_action :set_project
  end

  class_methods do
    def project_optional(**options)
      skip_before_action :set_project
      before_action :set_optional_project, **options
    end
  end

  private
    def set_project
      @project = Current.user.visible_projects.find(params[:project_id])
    end

    def set_optional_project
      @project = Current.user.visible_projects.find_by(id: params[:project_id])
    end

    def ensure_manageable
      raise Authorization::Forbidden unless @project.manageable_by?(Current.user)
    end
end
