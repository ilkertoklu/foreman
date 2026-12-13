class ApplicationJob < ActiveJob::Base
  self.enqueue_after_transaction_commit = true

  rescue_from ActiveJob::DeserializationError, with: :discard_when_its_record_is_gone

  private
    def discard_when_its_record_is_gone(error)
      raise error unless error.cause.is_a?(ActiveRecord::RecordNotFound)
    end
end
