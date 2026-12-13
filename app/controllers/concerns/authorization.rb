module Authorization
  extend ActiveSupport::Concern

  class Forbidden < StandardError; end

  included do
    before_action :keep_guests_out
  end

  class_methods do
    def require_owner(**options)
      before_action :ensure_owner, **options
    end

    def allow_guests(writing: false, **options)
      skip_before_action :keep_guests_out, **options
      before_action (writing ? :keep_guests_to_pages : :keep_guests_to_reading), **options
    end
  end

  private
    def ensure_owner
      raise Forbidden unless Current.user&.owner?
    end

    def keep_guests_out
      raise ActiveRecord::RecordNotFound if Current.user&.guest?
    end

    def keep_guests_to_reading
      raise ActiveRecord::RecordNotFound if Current.user&.guest? && !(request.get? && request.format.html?)
    end

    def keep_guests_to_pages
      raise ActiveRecord::RecordNotFound if Current.user&.guest? && !(request.format.html? || request.format.turbo_stream?)
    end
end
