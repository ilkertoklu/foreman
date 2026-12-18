class DecisionsController < ApplicationController
  def index
    @queue = Decision::Queue.new(Current.user)
    @decision = @queue.pick(params[:selected], view: requested_view)
    @view = @decision ? @queue.view_of(@decision) : requested_view
    if @queue.empty?
      @gallery = Agent::RecipeGallery.new(Current.user)
      @agents = Current.user.agents.alphabetically.includes(:pause, :last_run)
      @connections = Current.user.available_connections.alphabetically
      @models_available = ChatModel.available.any?
    end

    redirect_to helpers.decision_view_path(@decision, @view) if moved_to_another_decision_or_list?
  end

  private
    def requested_view
      params[:view].presence_in(Decision::Queue::VIEWS) || Decision::Queue::VIEWS.first
    end

    def moved_to_another_decision_or_list?
      @decision && params[:selected].present? && (params[:selected] != @decision.id.to_s || requested_view != @view)
    end
end
