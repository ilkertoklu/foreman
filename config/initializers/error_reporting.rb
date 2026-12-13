class HandledErrorLogger
  def report(error, handled:, severity:, context:, source: nil)
    Rails.logger.error "#{error.class}: #{error.message}\n#{Array(error.backtrace).first(5).join("\n")}" if handled
  end
end

Rails.error.subscribe(HandledErrorLogger.new)
