require_relative "boot"

require "rails/all"

Bundler.require(*Rails.groups)

module Foreman
  def self.billing?
    Rails.configuration.x.billing
  end

  class Application < Rails::Application
    config.load_defaults 8.1

    config.autoload_lib(ignore: %w[assets tasks])

    config.active_storage.draw_routes = false
    config.active_storage.variant_processor = :disabled
    config.active_storage.analyzers = []
    config.active_storage.previewers = []
    initializer "image_file.transformer", after: "active_storage.configs" do
      config.after_initialize { ActiveStorage.variant_transformer = ImageFile::Transformer }
    end

    config.action_dispatch.rescue_responses["Authorization::Forbidden"] = :forbidden

    config.x.inbound_email_domain = ENV.fetch("INBOUND_EMAIL_DOMAIN", "inbound.foreman.example")
    config.x.support_email = ENV.fetch("SUPPORT_EMAIL", "support@foreman.example")
    config.x.billing = Rails.env.local? || ENV["BILLING"] == "true"
  end
end
