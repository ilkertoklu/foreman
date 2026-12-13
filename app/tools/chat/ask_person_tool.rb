class Chat::AskPersonTool < RubyLLM::Tool
  def self.tool_name = "ask_person"

  description <<~TEXT
    Asks the person a multiple-choice question when you are unsure and the choice is theirs to make: which price,
    which recipient, which of two conflicting figures. Don't guess in those cases; ask. The work stops until they
    answer, and their answer comes back as this tool's result. Offer 2 to #{Chat::Question::MAX_OPTIONS} options,
    recommend one and say why. Write everything in English. The person may also write their own answer or close
    the question unanswered; then don't pick an option yourself.
  TEXT

  parameters(
    type: "object", additionalProperties: false, required: %w[ question options recommended reason ],
    properties: {
      question: { type: "string", maxLength: Chat::Question::QUESTION_LIMIT, description: "The question, in one sentence, e.g. \"Which price should I use?\"" },
      options: {
        type: "array", minItems: 2, maxItems: Chat::Question::MAX_OPTIONS,
        items: {
          type: "object", additionalProperties: false, required: %w[ label then ],
          properties: {
            label: { type: "string", maxLength: Chat::Question::LABEL_LIMIT, description: "The option, short, e.g. \"List price ($1,200)\"" },
            then: { type: "string", maxLength: Chat::Question::THEN_LIMIT, description: "What you will do next if it is chosen, e.g. \"I’ll send the quote at the list price.\"" }
          }
        }
      },
      recommended: { type: "integer", minimum: 0, description: "Index of the option you recommend, counting from 0." },
      reason: { type: "string", maxLength: Chat::Question::REASON_LIMIT, description: "Why you recommend it, in one sentence, from what you read." },
      answer_by: { type: "string", description: "Optional. When the answer is needed, as an ISO 8601 time with offset, e.g. \"2026-11-24T16:00:00-05:00\"." }
    }
  )

  def execute(**arguments)
    if (problem = Chat::Question.problem_with(arguments))
      { error: "Couldn’t ask the question: #{problem} Fix it and ask again." }
    else
      question = Chat::Question.new(arguments: arguments)
      answer = ask(question.text, &question.fields)
      answer ? question.result_for(**answer) : Chat::Question::DISMISSED
    end
  end
end
