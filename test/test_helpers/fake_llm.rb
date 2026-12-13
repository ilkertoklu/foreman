class FakeLLM < RubyLLM::Provider
  protocol :responses, RubyLLM::Protocols::Responses

  class << self
    def configuration_requirements = []
    def local? = true
  end

  def api_base = "http://fake-llm.invalid"
end

RubyLLM::Provider.register :fake, FakeLLM, models: File.expand_path("fake_llm_models.json", __dir__)

FakeLLM::OFFERED_MODELS = Rails.configuration.x.chat_models
FakeLLM::CHAT_MODELS = [ { id: "fake-model", provider: "fake", name: "Sample Model" } ].freeze
FakeLLM::THINKER = { id: "fake-thinker", provider: "fake", name: "Sample Thinker" }.freeze

Rails.configuration.x.chat_models = FakeLLM::CHAT_MODELS
Rails.configuration.x.web_search_prices = { "fake" => 0.01 }
