Rails.application.config.to_prepare do
  Turbo::StreamsChannel.class_eval do
    def subscribed
      reject
    end
  end
end
