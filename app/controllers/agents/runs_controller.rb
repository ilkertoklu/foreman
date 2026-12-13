class Agents::RunsController < ApplicationController
  include AgentScoped, AnswerRateLimited

  def create
    if run = @agent.run_later(rehearsal: params.dig(:run, :rehearsal) == "1")
      redirect_to chat_path(run)
    else
      redirect_to @agent, alert: ChatModel::NONE_AVAILABLE
    end
  end
end
