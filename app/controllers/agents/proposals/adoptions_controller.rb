class Agents::Proposals::AdoptionsController < ApplicationController
  include ProposalScoped, BuildsAgents

  def new
    @agent = @proposal.agent
    @choices = form_choices
  end

  def create
    @agent = Current.user.agents.new(agent_params)

    if @proposal.adopt(@agent)
      redirect_to @proposal.chat, notice: "#{@agent.name} is set up."
    elsif @agent.errors.any?
      @choices = form_choices
      render :new, status: :unprocessable_content
    else
      redirect_already_decided
    end
  end
end
