class TeamsThread < ApplicationRecord
  include TeamsBot::Replying

  belongs_to :teams_place
  belongs_to :chat, optional: true

  def hear(text, from:, agent:)
    if text.blank?
      say "For now I can only read written messages."
    elsif agent.paused?
      say_cant_answer
    elsif chat&.agent == agent
      continue "#{from}: #{text}"
    else
      start agent, "#{from}: #{text}"
    end
  end

  def reply(from: nil)
    return unless awaiting_reply? && chat

    if chat.idle?
      say answer(from) unless chat.stopped?
      update! awaiting_reply: false
    elsif chat.waiting_for_approval?
      say "This step is waiting for the team’s approval. Once it’s approved, I’ll write the answer here."
    elsif chat.failed?
      say_cant_answer
      update! awaiting_reply: false
    end
  end

  private
    def start(agent, question)
      if (run = agent.start_run(trigger: :teams_mention))
        update! chat: run, awaiting_reply: true
        keep_typing
        run.post question
        run.broadcast_run_started
      else
        say_cant_answer
      end
    end

    def say_cant_answer
      say "I can’t answer right now. Ask again in a little while."
    end
end
