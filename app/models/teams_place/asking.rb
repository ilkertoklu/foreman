module TeamsPlace::Asking
  extend ActiveSupport::Concern

  QUESTION = "Which agent should answer in Teams?"

  included do
    belongs_to :question, class_name: "Chat", optional: true
  end

  def answer_with(agent, attributes = {})
    update(attributes.merge(agent: agent)).tap { settle_question if it && agent }
  end

  private
    def ask_who_answers(asker_name)
      asked = with_lock do
        next false if asking? || (decider = deciding_owner).nil? || (model = ChatModel.default_for(decider)).nil?

        update! question: decider.chats.create!(account: account, creator: decider, model: model.id, provider: model.provider, title: title)
        question.add_message role: :assistant, content: "#{asker_name} mentioned Foreman in Teams, but there’s no agent there to answer.",
          tool_calls: { choosing_call.id => choosing_call }
      end
      question.respond_later if asked
    end

    def asking?
      question.present? && question.tool_calls.where(result_id: nil).exists?
    end

    def deciding_owner
      account.owners.find_by(id: added_by_id) || account.owners.order(:created_at).first
    end

    def choosing_call
      @choosing_call ||= RubyLLM::ToolCall.new(id: "call_#{SecureRandom.hex(12)}", name: Chat::TeamsAgentTool.tool_name,
        arguments: { "agents" => shared_agents.map { { "id" => it.id.to_s, "name" => it.name } } })
    end

    def settle_question
      if asking? && (call = question.undecided_tool_calls.first)
        question.answer_question call, { "answer" => Chat::TeamsAgentTool.choice_for(agent, call) }, by: question.creator
      end
    end
end
