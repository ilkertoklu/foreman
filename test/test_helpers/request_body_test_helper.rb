module RequestBodyTestHelper
  extend ActiveSupport::Concern

  Sent = Class.new(StandardError)

  NOWHERE = "http://127.0.0.1:9"

  MODELS = { claude: [ "claude-sonnet-5-5", "anthropic" ], gemini: [ "gemini-3.8-flash", "gemini" ], qwen: [ "Qwen3.8-27B", "hetzner" ], luna: [ "gpt-6-luna", "openai" ] }.freeze

  included do
    setup do
      registry = registry_with_shipped_models
      @registry = RubyLLM::Models.method(:instance)
      RubyLLM::Models.define_singleton_method(:instance) { registry }
    end

    teardown { RubyLLM::Models.define_singleton_method(:instance, @registry) }
  end

  private
    def registry_with_shipped_models
      shipped = RubyLLM::Models.models_from_bundle.select { [ it.id, it.provider ].in?(MODELS.values) }
      RubyLLM::Models.new(RubyLLM.models.all_including_unlisted + shipped)
    end

    def start(model, files:)
      id, provider = MODELS.fetch(model)
      @user.chats.create!(model: id, provider: provider).tap do |chat|
        chat.with_context(offline)
        chat.post "Review the attachments", files: files
      end
    end

    def offline
      RubyLLM.context do |config|
        %w[ anthropic openai gemini hetzner ].each do |provider|
          config.public_send("#{provider}_api_key=", "any-key-will-do")
          config.public_send("#{provider}_api_base=", NOWHERE)
        end
      end
    end

    def sent_body(chat)
      ChatAgent.new(chat: chat, persist_instructions: false)
      chat.to_llm.before_request { |payload| raise Sent, payload.to_json }
      chat.reply
      flunk "#{chat.model_id}: #{chat.reload.reply_error}"
    rescue Sent => sent
      JSON.parse(sent.message)
    end

    def sent_text(chat)
      strings_in(turns(sent_body(chat))).join("\n")
    end

    def turns(body)
      Array(body["messages"] || body["contents"] || body["input"]).reject { instruction?(it) }
    end
end
