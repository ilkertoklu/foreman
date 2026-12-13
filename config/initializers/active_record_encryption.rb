if Rails.env.local? && Rails.application.credentials.active_record_encryption.blank?
  Rails.application.configure do
    config.active_record.encryption.primary_key = "development-primary-key-not-secret"
    config.active_record.encryption.deterministic_key = "development-deterministic-key-not-secret"
    config.active_record.encryption.key_derivation_salt = "development-key-derivation-salt-not-secret"
  end
end
