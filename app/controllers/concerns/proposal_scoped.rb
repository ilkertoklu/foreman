module ProposalScoped
  extend ActiveSupport::Concern

  included do
    before_action :set_proposal
  end

  private
    def set_proposal
      @proposal = Agent::Proposal.pending_for(Current.user, params[:proposal_id])
      redirect_already_decided unless @proposal
    end

    def redirect_already_decided
      redirect_to agents_recipes_path, notice: "Someone has already decided on this proposal."
    end
end
