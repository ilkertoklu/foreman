module AssistantsHelper
  MODEL_MAKERS = { "openai" => "OpenAI", "anthropic" => "Anthropic", "gemini" => "Google" }.freeze

  def document_template_rows
    [ [ "powerpoint", "Presentation", :presentation, ".pptx,.potx" ], [ "word", "Document", :file_text, ".docx,.dotx" ], [ "excel", "Spreadsheet", :sheet, ".xlsx,.xltx" ] ]
  end

  def document_templates_description(description)
    if Current.account.code_execution_enabled?
      description
    else
      "#{description} Running code is off for the account, so the assistant can’t make files right now. An account owner can turn on Running code on the Account page."
    end
  end

  def model_maker(chat_model)
    if chat_model.free?
      Foreman.billing? ? "Open-source model, #{Plan::FREE_REQUESTS_PER_DAY} answers a day per account" : "Open-source model"
    else
      "#{MODEL_MAKERS.fetch(chat_model.provider, chat_model.provider.titleize)} model"
    end
  end

  def model_rate(chat_model)
    return unless Foreman.billing?

    if chat_model.free?
      credits_per_answer(chat_model)
    elsif chat_model.typical_credits_answers.positive?
      "A typical answer costs #{typical_credits(chat_model)} · the median of answers in every account over the last 30 days"
    else
      tokens = ChatModel::TYPICAL_ANSWER_TOKENS.transform_values { number_with_delimiter(it) }
      "A typical answer costs #{typical_credits(chat_model)} · priced at #{tokens[:input]} input and #{tokens[:output]} output tokens"
    end
  end

  def share_of_limit(length, limit)
    (length * 100.0 / limit).ceil
  end
end
