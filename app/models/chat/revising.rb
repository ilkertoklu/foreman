module Chat::Revising
  extend ActiveSupport::Concern

  def ask_again(message, model: nil)
    question = message.user? ? message : messages.questions.where(id: ...message.id).last
    return false unless question && !running? && pending_questions.none?

    transaction do
      switch_to model if model
      if failed_answering?(question)
        keep_files_code_made_since(question)
      else
        messages.where(id: (question.id + 1)..).destroy_all
      end
    end
    respond_later
    true
  end

  def switch_to(chat_model)
    unless self.chat_model == chat_model
      self.thinking_effort = thinking_effort.presence_in(chat_model.efforts)
      with_model chat_model.id, provider: chat_model.provider
    end
  end

  private
    def failed_answering?(question)
      failed? && question == messages.questions.last
    end
end
