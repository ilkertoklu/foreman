class Decisions::PreviewsController < ApplicationController
  def show
    response.headers["Cache-Control"] = "no-store"
    render json: preview
  end

  private
    def preview
      waiting = Decision::Queue.new(Current.user).now
      count, first = waiting.size, waiting.first
      described = "#{first.source_name} · #{first.summary}" if first

      case count
      when 0 then { title: "No decisions left", body: "Everything has been decided." }
      when 1 then { title: "One decision is waiting for you", body: described, path: decisions_path(selected: first.id) }
      else { title: "#{count} decisions are waiting for you", body: "Next: #{described}", path: decisions_path(selected: first.id) }
      end
    end
end
