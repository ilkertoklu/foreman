require "test_helper"

class ProductionSettingsTest < ActiveSupport::TestCase
  SETTINGS = {
    "APP_HOST" => "foreman.test", "MAIL_FROM" => "notifications@foreman.test", "INBOUND_EMAIL_DOMAIN" => "inbound.foreman.test",
    "SMTP_ADDRESS" => "smtp.foreman.test", "SUPPORT_EMAIL" => "support@foreman.test", "RAILS_INBOUND_EMAIL_PASSWORD" => "relay"
  }
  ENCRYPTION_KEYS = { primary_key: "primary", deterministic_key: "deterministic", key_derivation_salt: "salt" }

  test "production boots with every setting" do
    assert_nothing_raised { boot_production }
  end

  test "production refuses to boot without the support address" do
    error = assert_raises(RuntimeError) { boot_production without: "SUPPORT_EMAIL" }
    assert_match "SUPPORT_EMAIL", error.message
  end

  test "production refuses to boot without the inbound email password" do
    error = assert_raises(RuntimeError) { boot_production without: "RAILS_INBOUND_EMAIL_PASSWORD" }
    assert_match "RAILS_INBOUND_EMAIL_PASSWORD", error.message
  end

  test "production refuses to boot without the encryption keys in the credentials" do
    error = assert_raises(RuntimeError) { boot_production credentials: ActiveSupport::OrderedOptions.new }
    assert_match "active_record_encryption", error.message
  end

  test "the inbound email password may live in the credentials" do
    credentials = ActiveSupport::OrderedOptions.new.merge(active_record_encryption: ENCRYPTION_KEYS, action_mailbox: { ingress_password: "relay" })

    assert_nothing_raised { boot_production without: "RAILS_INBOUND_EMAIL_PASSWORD", credentials: credentials }
  end

  private
    def boot_production(without: nil, credentials: ActiveSupport::OrderedOptions.new.merge(active_record_encryption: ENCRYPTION_KEYS))
      previous_env, previous_credentials, previous_variables = Rails.env, Rails.application.credentials, ENV.to_h

      ENV.replace(ENV.to_h.except(*SETTINGS.keys, "SECRET_KEY_BASE_DUMMY").merge(SETTINGS.except(without)))
      Rails.env, Rails.application.credentials = "production", credentials

      load Rails.root.join("config/initializers/production_settings.rb").to_s
    ensure
      Rails.env, Rails.application.credentials = previous_env, previous_credentials
      ENV.replace(previous_variables)
    end
end
