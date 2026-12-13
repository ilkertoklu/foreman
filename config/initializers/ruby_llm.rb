RubyLLM.configure do |config|
  credential = ->(name) { ENV[name.to_s.upcase].presence || Rails.application.credentials.dig(name) }

  config.anthropic_api_key = credential.(:anthropic_api_key)
  config.openai_api_key = credential.(:openai_api_key)
  config.gemini_api_key = credential.(:gemini_api_key)
  config.hetzner_api_key = credential.(:hetzner_api_key)

  config.default_model = credential.(:default_model)

  config.context_budget = { per_result: 0.25, per_request: 0.7 }
  config.file_converters["application/pdf"] = ->(file) { FileText::Pdf.call(file) }
  longest_silent_thinking = 5.minutes
  config.stream_idle_timeout = longest_silent_thinking.to_i

  config.sandbox = "CodeSandbox" unless ENV["CODE_SANDBOX"] == "off"

  config.log_file = Rails.root.join("log/#{Rails.env}.log").to_s unless Rails.env.production?
  config.log_bodies = false
end

Rails.application.config.to_prepare do
  ActiveSupport.on_load(:active_record) { RubyLLM::ActiveRecord::ToolCall.include ToolCall::Decidable, ToolCall::Files }
end

RubyLLM::CodeExecution.rescue_from "MXC::Error" do |error|
  { error: "The sandbox failed: #{error.message}" }
end

Rails.application.config.x.chat_models = [
  { id: "claude-sonnet-5-5", provider: "anthropic", name: "Claude Sonnet 5.5", maker: "claude", description: "Fits any job, from writing to work with many steps." },
  { id: "claude-opus-5-5", provider: "anthropic", name: "Claude Opus 5.5", maker: "claude", description: "The most capable Claude, for deep thinking and analysis." },
  { id: "gpt-6-sol", provider: "openai", name: "GPT-6 Sol", maker: "openai", description: "Reasons through complex work with many steps." },
  { id: "gpt-6-luna", provider: "openai", name: "GPT-6 Luna", maker: "openai", description: "Fast and affordable, for everyday work.", default: true },
  { id: "gemini-3.8-flash", provider: "gemini", name: "Gemini 3.8 Flash", maker: "gemini", description: "Fast, for everyday work and short answers." },
  { id: "Qwen3.8-27B", provider: "hetzner", name: "Qwen 3.8#{" (free)" if Foreman.billing?}", maker: "qwen", description: "For short, simple jobs.", free: true }
]

Rails.application.config.x.web_search_prices = { "anthropic" => 0.01, "openai" => 0.01, "gemini" => 0.014 }
