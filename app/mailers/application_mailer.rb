class ApplicationMailer < ActionMailer::Base
  default from: ENV.fetch("MAIL_FROM", "Foreman <notifications@foreman.example>")
  layout "mailer"

  rescue_from ActiveJob::DeserializationError do |error_loading_record|
    raise error_loading_record unless error_loading_record.cause.is_a?(ActiveRecord::RecordNotFound)
  end
end
