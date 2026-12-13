class SecretPathsLogger < Rails::Rack::Logger
  private
    def started_request_message(request)
      super.sub(%r{(/(?:hooks|join)/)[^/?"]+}, '\1[FILTERED]')
    end
end

Rails.application.config.middleware.swap Rails::Rack::Logger, SecretPathsLogger, Rails.application.config.log_tags
