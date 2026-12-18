module Chat::Titling
  extend ActiveSupport::Concern

  EXCERPT = 1_000

  class_methods do
    def auto_title(content)
      content.to_s.squish.truncate(60, omission: "…")
    end
  end

  def rename(title)
    update! title: title
    broadcast_title
  end

  def generate_title
    question, answer = first_exchange
    return if run? || answer.blank? || !auto_titled? || chat_model.nil? || !account.can_spend?(chat_model)

    text = account.charge_usage_to(creator, workflow: "chat_title", chat: self) do
      TitleAgent.chat(account:, model: chat_model.id, provider: chat_model.provider)
        .ask("Question: #{question.first(EXCERPT)}\n\nAnswer: #{answer.first(EXCERPT)}").content
    end

    if (generated = text.to_s.lines.first.to_s.squish.delete('"“”').chomp(".").truncate(60, omission: "…")).present? && auto_titled?
      rename generated
    end
  rescue *Upstream::FAILURES, Account::Credits::Exhausted, Account::Credits::FreeLimitReached
    nil
  end

  private
    def first_exchange
      question = messages.questions.order(:id).pick(:content)
      answer = messages.answers.with_content.order(:id).first
      [ question, (Chat::ToolActivity::Turns.new(self).disclosed(answer) if answer) ]
    end

    def auto_titled?
      title.blank? || title == self.class.auto_title(messages.questions.order(:id).pick(:content))
    end
end
