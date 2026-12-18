class Decision::Queue
  include Enumerable

  VIEWS = %w[ now snoozed ].freeze

  delegate :each, :size, :empty?, :first, to: :decisions

  def initialize(user)
    @user = user
  end

  def decisions
    @decisions ||= begin
      snoozes = @user.decision_snoozes.active.pluck(:tool_call_id, :snoozed_until).to_h
      waiting = @user.pending_decisions.includes(message: { chat: [ { creator: :connections }, :account, :agent, :teams_conversation, :whatsapp_conversation ] })
      Decision.for(waiting.to_a, snoozes: snoozes).partition { !it.snoozed? }.flatten
    end
  end

  def now
    decisions.reject(&:snoozed?)
  end

  def now_count
    @decisions ? now.size : @user.pending_decisions.where.not(id: @user.decision_snoozes.active.select(:tool_call_id)).count
  end

  def snoozed
    decisions.select(&:snoozed?)
  end

  def pile(view)
    view == "snoozed" ? snoozed : now
  end

  def view_of(decision)
    decision.snoozed? ? "snoozed" : "now"
  end

  def find_by_id(id)
    decisions.find { it.id == id.to_i } if id.present?
  end

  def pick(id, view: "now")
    among = pile(view)
    find_by_id(id) || following(id, among) || among.first
  end

  def after(decision)
    among = pile(view_of(decision))
    among[(among.index(decision) + 1) % among.size] unless among.size < 2
  end

  def version
    ActiveSupport::Digest.hexdigest(decisions.map { [ it.id, it.snoozed_until&.to_i ] }.to_s)
  end

  private
    def following(id, among)
      if id.present? && (decided = RubyLLM::ActiveRecord::ToolCall.find_by(id: id))
        among.find { ([ it.waiting_since, it.id ] <=> [ decided.created_at, decided.id ]) == 1 }
      end
    end
end
