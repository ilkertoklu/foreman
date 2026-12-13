module Message::Searchable
  extend ActiveSupport::Concern

  TERM_LIMIT = 10

  included do
    after_create_commit -> { index_for_search }, if: -> { user? || assistant? }
    after_update_commit -> { index_for_search }, if: -> { (user? || assistant?) && saved_change_to_content? }
    after_destroy_commit :remove_from_search
  end

  class_methods do
    def matching(query, account:)
      terms = search_terms(query)

      if terms.any?
        joins("JOIN message_terms ON message_terms.rowid = messages.id")
          .where("message_terms MATCH ?", %(account : "#{account_mark(account.id)}" AND terms : (#{terms.map { %("#{it}") }.join(" OR ")})))
          .order(Arel.sql("message_terms.rank"))
      else
        none
      end
    end

    def account_mark(account_id)
      "<a#{account_id}>"
    end

    def search_terms(query)
      query.to_s.scan(/[\p{L}\p{N}]{3,}/).uniq.first(TERM_LIMIT)
    end

    def mentions?(text, query)
      folded = fold(text)
      search_terms(query).any? { folded.include?(fold(it)) }
    end

    def excerpt(text, query, length:)
      text = text.to_s
      start = search_terms(query).filter_map { text.downcase.index(it.downcase) }.min || 0
      from = [ start - length / 3, 0 ].max
      "#{"…" if from.positive?}#{text[from, length].to_s.squish}#{"…" if from + length < text.size}"
    end

    def fold(text)
      ActiveSupport::Inflector.transliterate(text.to_s).downcase
    end
  end

  private
    def index_for_search
      remove_from_search
      if content.present?
        self.class.connection.exec_insert("INSERT INTO message_terms (rowid, account, terms) VALUES (?, ?, ?)", nil,
          [ id, self.class.account_mark(chat.account_id), content ])
      end
    end

    def remove_from_search
      self.class.connection.exec_delete("DELETE FROM message_terms WHERE rowid = ?", nil, [ id ])
    end
end
