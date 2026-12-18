class Message < ApplicationRecord
  include Searchable

  acts_as_message
  has_many :feedbacks, dependent: :delete_all
  has_many :forks, class_name: "Chat", foreign_key: :forked_from_id, inverse_of: :forked_from

  scope :questions, -> { where(role: "user") }
  scope :answers, -> { where(role: "assistant") }
  scope :questions_and_answers, -> { where(role: %w[ user assistant ]) }
  scope :tool_results, -> { where(role: "tool") }
  scope :with_content, -> { where.not(content: [ nil, "" ]) }

  after_create_commit -> { chat.broadcast_appended(self) }, if: -> { user? || assistant? }
  after_destroy_commit -> { chat.broadcast_removed(self) }, if: -> { assistant? && content.blank? }, unless: :destroyed_by_association

  URL_PATTERN = %r{https?://[^\s<>"'`)\]]+[^\s<>"'`)\].,;:!?]}
  LINK_PATTERN = /\[([^\]\n]{1,200})\]\((#{URL_PATTERN})\)/
  ADDRESS_PATTERN = %r{(?:https?://|www\.)[^\s<>"'`)\]]*[^\s<>"'`)\].,;:!?]}i
  HIDDEN_LINK = "(link hidden)"
  RUN_INPUT = %r{^<data>\n(.*)\n</data>$}m
  EXCERPT_LENGTH = 160

  def self.unescaped(text)
    text.to_s.gsub(/\\[nrt]/, " ").gsub("\\/", "/").gsub('\\"', '"')
  end

  Source = Data.define(:url, :title, :from) do
    def initialize(url:, title:, from: nil) = super

    def web? = from == "web"
  end
  SOURCE_LIMIT = 8

  WebSearch = Data.define(:searches, :pages_found)

  def record_sources
    calls = turn_tool_calls
    links = (cited_web_pages + calls.flat_map { linked_sources(it.result&.content.to_s, from: it.tool_call_id) }).uniq(&:url).first(SOURCE_LIMIT)

    update_column :sources, {
      "links" => links.map(&:to_h), "web_search" => turn_web_search&.to_h, "calls" => calls.map(&:tool_call_id)
    }.compact
  end

  def sources
    Array(sourcing["links"]).map { Source.new(url: it["url"], title: it["title"], from: it["from"]) }
  end

  def web_search
    WebSearch.new(**sourcing["web_search"].symbolize_keys) if sourcing["web_search"]
  end

  def source_call_ids
    Array(sourcing["calls"])
  end

  def code_report
    @code_report ||= JSON.parse(whole_content.to_s).then { it.is_a?(Hash) ? it : {} }
  rescue JSON::ParserError, RubyLLM::FileNotFoundError
    @code_report = {}
  end

  def starts_run?
    chat.run? && id == chat.opening_question_id
  end

  def run_input
    content.to_s[RUN_INPUT, 1]
  end

  def excerpt_for(viewer)
    disclosed = Chat::ToolActivity::Turns.new(chat, viewer: viewer).disclosed(self)
    Nokogiri::HTML5.fragment(Commonmarker.to_html(disclosed)).text.squish.truncate(EXCERPT_LENGTH, separator: " ", omission: "…")
  end

  def fork_by(reader)
    forks.find_by(creator: reader)
  end

  def feedback_from(user)
    feedbacks.find { it.user_id == user&.id }
  end

  def rate(rating, by:)
    feedbacks.create_or_find_by!(user: by) { it.rating = rating }.update!(rating:)
  end

  def unrate(by:)
    feedbacks.where(user: by).delete_all
  end

  def user?
    role == "user"
  end

  def stops_the_reply?
    user? || finish_reason == :cancelled
  end

  def assistant?
    role == "assistant"
  end

  private
    def sourcing
      self[:sources].to_h
    end

    def whole_content
      spilled_path ? RubyLLM::ActiveRecord::FileStore.new(chat).read(spilled_path) : content
    end

    def turn_tool_calls
      chat.tool_calls.where(message_id: turn_messages.select(:id)).includes(:result).to_a
    end

    def turn_web_search
      searches = turn_answers.sum { it.tokens.server_tool_use.to_h["web_search_requests"].to_i }
      WebSearch.new(searches: searches, pages_found: (turn_answers.flat_map(&:web_sources) + cited_web_pages).uniq(&:url).size) if searches.positive?
    end

    def cited_web_pages
      @cited_web_pages ||= turn_answers.flat_map(&:citations).select { web_link?(it.url) }
        .map { Source.new(url: it.url, title: it.title, from: "web") }.uniq(&:url)
    end

    def linked_sources(text, from:)
      if (search_results = RubyLLM::SearchResults.from_content(text))
        search_results.results.filter_map { Source.new(url: it[:url], title: it[:title], from: from) if web_link?(it[:url]) }
      else
        text = self.class.unescaped(text)
        titles = text.scan(LINK_PATTERN).to_h { |title, url| [ url, title ] }
        text.scan(URL_PATTERN).map { Source.new(url: it, title: titles[it], from: from) }
      end
    end

    def web_link?(url)
      url.to_s.match?(%r{\Ahttps?://}i)
    end

    def turn_answers
      @turn_answers ||= turn_messages.answers.includes(:ruby_llm_usages).to_a
    end

    def turn_messages
      turn_start = chat.messages.questions.where(id: ...id).maximum(:id) || 0
      chat.messages.where(id: turn_start..id)
    end
end
