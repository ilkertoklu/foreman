class Decisions::SnoozesController < ApplicationController
  def create
    queue = Decision::Queue.new(Current.user)
    decision = queue.find_by_id(params[:decision_id]) or raise ActiveRecord::RecordNotFound
    view, following = queue.view_of(decision), queue.after(decision)

    decision.snooze(by: Current.user)
    redirect_to helpers.decision_view_path(following, view), notice: "Snoozed for an hour. You’ll find it under Snoozed."
  end
end
