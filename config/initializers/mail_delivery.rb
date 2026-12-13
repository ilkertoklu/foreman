ActiveSupport.on_load(:action_mailer) do
  ActionMailer::MailDeliveryJob.retry_on Net::OpenTimeout, Net::ReadTimeout, Socket::ResolutionError,
    Errno::ECONNREFUSED, Errno::ECONNRESET, Net::SMTPServerBusy, wait: :polynomially_longer
end
