class Agents::Proposals::TrialsController < ApplicationController
  include ProposalScoped, BuildsAgents, AnswerRateLimited

  def create
    @agent = Current.user.agents.new(agent_params)

    if (trial = @agent.try_out)
      redirect_to trial
    elsif @agent.errors.any?
      @choices = form_choices
      render :new, status: :unprocessable_content
    else
      redirect_back_or_to new_agents_proposal_adoption_path(@proposal), alert: ChatModel::NONE_AVAILABLE
    end
  end
end
