module Chat::Forking
  extend ActiveSupport::Concern

  included do
    belongs_to :forked_from, class_name: "Message", optional: true
  end

  def forked?
    forked_from_id?
  end

  def fork_for(reader, from:)
    question = messages.questions.where(id: ...from.id).order(:id).last
    return unless from.assistant? && from.chat_id == id && question && forkable_by?(reader)

    from.fork_by(reader) || start_fork(reader, from: from, question: question)
  end

  private
    def forkable_by?(user)
      conversation? && user.present? && user != creator && accessible_to?(user)
    end

    def start_fork(reader, from:, question:)
      model = chat_model || ChatModel.default_for(reader) or return

      fork = transaction do
        Chat.create!(creator: reader, account: account, project: (project if reader.visible_projects.exists?(project_id)),
          agent: (agent if agent&.accessible_to?(reader)), model: model.id, provider: model.provider, web_search: web_search,
          forked_from: from, title: "#{display_title} · with my sources").tap do |fork|
          history_read_by(reader, before: question).each { |message, text| fork.add_message seed(message, text) }
        end
      end
      fork.post question.content, files: question.attachments.map(&:blob)
      fork
    end

    def seed(message, text)
      message.user? ? { role: :user, content: text, attachments: message.attachments.map(&:blob) } : { role: :assistant, content: text }
    end
end
