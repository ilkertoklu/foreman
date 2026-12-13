if Rails.env.production? && !ENV["SECRET_KEY_BASE_DUMMY"]
  missing = %w[ APP_HOST MAIL_FROM INBOUND_EMAIL_DOMAIN SMTP_ADDRESS SUPPORT_EMAIL ].select { ENV[it].blank? }

  inbound_email_password = Rails.application.credentials.dig(:action_mailbox, :ingress_password) || ENV["RAILS_INBOUND_EMAIL_PASSWORD"]
  missing << "RAILS_INBOUND_EMAIL_PASSWORD" if inbound_email_password.blank?

  missing << "active_record_encryption in credentials (bin/rails db:encryption:init)" if Rails.application.credentials.active_record_encryption.blank?

  raise "Missing production settings: #{missing.join(", ")}" if missing.any?
end
