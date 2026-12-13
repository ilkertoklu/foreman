module Chat::Recalling
  extend ActiveSupport::Concern

  Result = Data.define(:chat, :message, :text)

  included do
    scope :asked_during, ->(days) { where(id: Message.questions.where(created_at: days).select(:chat_id)) }
  end

  class_methods do
    def search(query, by:, limit: 20)
      hits = Message.matching(query, account: by.account).where(chat_id: accessible_to(by).main_chats.select(:id)).limit(limit * 5).includes(:chat).to_a
      texts = readable_texts(hits, by)
      hits = hits.select { Message.mentions?(texts[it], query) }.uniq(&:chat_id).first(limit)
      chats = accessible_to(by).where(id: hits.map(&:chat_id)).includes(:project, :agent, :creator).index_by(&:id)
      results = hits.map { Result.new(chat: chats[it.chat_id], message: it, text: texts[it]) }

      if (words = Message.search_terms(query)).any? && results.size < limit
        titled = accessible_to(by).main_chats.where.not(id: chats.keys)
          .where(words.map { "chats.title LIKE ?" }.join(" OR "), *words.map { "%#{sanitize_sql_like(it)}%" })
          .recent.includes(:project, :agent, :creator).limit(limit - results.size)
        results += titled.map { Result.new(chat: it, message: nil, text: nil) }
      end

      results
    end

    private
      def readable_texts(messages, viewer)
        turns = {}
        messages.to_h do |message|
          text = message.content.to_s
          if message.assistant?
            text = (turns[message.chat_id] ||= Chat::ToolActivity::Turns.new(message.chat, viewer: viewer)).disclosed(message)
          end
          [ message, text ]
        end
      end
  end

  def recalls_other_chats?
    !runs_an_agent?
  end

  def recallable_chats
    chats = creator.accessible_chats.conversations.where.not(id: id)
    project ? chats.where(project: project) : chats
  end

  def transcript_read_by(reader)
    history_read_by(reader).map do |message, text|
      "#{message.user? ? "Question" : "Answer"} · #{message.created_at.strftime("%Y-%m-%d %H:%M")}\n#{text}"
    end.join("\n\n")
  end

  def history_read_by(reader, before: nil)
    turns = Chat::ToolActivity::Turns.new(self, viewer: reader)
    read = before ? messages.where(id: ...before.id) : messages

    read.includes(:ruby_llm_tool_calls, attachments_attachments: :blob).filter_map do |message|
      if message.user?
        [ message, message.content ]
      elsif message.assistant? && message.ruby_llm_tool_calls.none? && message.content.present?
        [ message, turns.disclosed(message) ]
      end
    end
  end
end
