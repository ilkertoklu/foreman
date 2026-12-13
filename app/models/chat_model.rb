class ChatModel
  TYPICAL_ANSWER_TOKENS = { input: 1_500, output: 500 }
  ANSWERS_FOR_MEDIAN = 20
  EFFORTS = {
    "" => Choice.new("Automatic", "The model decides."),
    "low" => Choice.new("Low", "Faster, and uses fewer credits."),
    "medium" => Choice.new("Medium"),
    "high" => Choice.new("High", "Thinks longer, and uses more credits."),
    "xhigh" => Choice.new("Very high"),
    "max" => Choice.new("Highest", "Thinks the longest, and uses the most credits.")
  }.freeze
  EFFORTS_WITHOUT_BILLING = EFFORTS.merge(
    "low" => Choice.new("Low", "Faster."),
    "high" => Choice.new("High", "Thinks longer."),
    "max" => Choice.new("Highest", "Thinks the longest.")
  ).freeze
  NONE_AVAILABLE = "No model is available right now. Try again in a little while."

  attr_reader :id, :provider, :name, :maker, :description

  class << self
    def all
      Rails.configuration.x.chat_models.map { new(**it) }
    end

    def available
      all.select(&:available?)
    end

    def for(id, provider)
      all.find { it.id == id && it.provider == provider }
    end

    def free_ids
      all.select(&:free?).map(&:id)
    end

    def effort_choices
      Foreman.billing? ? EFFORTS : EFFORTS_WITHOUT_BILLING
    end

    def web_search_price(provider)
      Rails.configuration.x.web_search_prices[provider.to_s]
    end

    def find_available(key)
      available.find { it.key == key }
    end

    def server_default
      available.find { it.id == RubyLLM.config.default_model }
    end

    def default_for(user)
      server_default || user.account.default_chat_model
    end

    def for_new_accounts
      all.find(&:default?)
    end

    def recommended_first
      available.sort_by { [ it.default? ? 0 : 1, it.typical_credits ] }
    end

    def find_or_default_for(user, key)
      find_available(key) || default_for(user)
    end

    def picker_for(user)
      recommended = default_for(user)
      others = available.reject { it.key == recommended&.key }.sort_by(&:typical_credits)
      cheaper, costlier = others.partition { it.typical_credits < recommended.typical_credits }
      Picker.new(recommended: recommended, everyday: [ recommended, *cheaper ].compact, costlier: costlier)
    end
  end

  Picker = Data.define(:recommended, :everyday, :costlier) do
    def all = everyday + costlier

    def choose(model)
      all.find { it.key == model&.key } || all.first
    end
  end

  def initialize(id:, provider:, name:, maker: nil, description: nil, free: false, default: false)
    @id, @provider, @name, @maker, @description, @free, @default = id, provider, name, maker, description, free, default
  end

  def free?
    @free
  end

  def default?
    @default
  end

  def key
    "#{provider}:#{id}"
  end

  def web_search?
    !free? && self.class.web_search_price(provider).present?
  end

  def web_search_credits
    self.class.web_search_price(provider).to_d * Plan::CREDITS_PER_DOLLAR if web_search?
  end

  def efforts
    @efforts ||= EFFORTS.keys.compact_blank & registered&.reasoning_option_values(:effort).to_a
  end

  def available?
    RubyLLM::Provider.resolve(provider)&.configured?(RubyLLM.config) && (free? || priced?)
  end

  def typical_credits
    credit_estimate.first
  end

  def typical_credits_answers
    credit_estimate.last
  end

  private
    def priced?
      registered&.price(:input).present?
    end

    def registered
      RubyLLM.models.find(id, provider: provider)
    rescue RubyLLM::ModelNotFoundError
      nil
    end

    def credit_estimate
      @credit_estimate ||= Rails.cache.fetch([ "chat_model/credit_estimate", key ], expires_in: 1.hour) do
        if free?
          [ 0, 0 ]
        elsif (answers = recent_answer_credits).size >= ANSWERS_FOR_MEDIAN
          [ median(answers), answers.size ]
        else
          [ credits_from_price, 0 ]
        end
      end
    end

    def recent_answer_credits
      question = Arel.sql(<<~SQL.squish)
        (SELECT MAX(messages.id) FROM messages
          WHERE messages.chat_id = ruby_llm_usages.chat_id AND messages.role = 'user' AND messages.id < ruby_llm_usages.message_id)
      SQL

      CreditCharge.joins(:usage, :chat).merge(Chat.conversations)
        .where(created_at: 30.days.ago.., ruby_llm_usages: { model: id, provider: provider, chat_type: "Chat", message_type: "Message" })
        .group("ruby_llm_usages.chat_id", question)
        .sum(:amount).values
    end

    def median(values)
      sorted = values.sort
      (sorted[(sorted.size - 1) / 2] + sorted[sorted.size / 2]) / 2
    end

    def credits_from_price
      registered.cost_for(RubyLLM::Tokens.new(**TYPICAL_ANSWER_TOKENS)).total.to_d * Plan::CREDITS_PER_DOLLAR
    end
end
