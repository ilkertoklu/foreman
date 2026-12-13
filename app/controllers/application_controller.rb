class ApplicationController < ActionController::Base
  BROWSERS_WITH_LIGHT_DARK_AND_POPOVERS = { safari: 17.5, chrome: 123, firefox: 125, opera: 109, ie: false }

  include Prefetching
  include Authentication
  include Authorization
  include RemembersLastAccount

  allow_browser versions: BROWSERS_WITH_LIGHT_DARK_AND_POPOVERS

  layout -> { "turbo_rails/frame" if turbo_frame_request? && !jump_panel_list_request? }

  stale_when_importmap_changes

  rescue_from ActionController::ParameterMissing, with: :refuse_form_older_than_its_action

  private
    def refuse_form_older_than_its_action(error)
      raise error unless request.format.turbo_stream?

      Rails.error.report(error, severity: :warning, context: { answered_as: :outdated_form })

      redirect_back_or_to root_path, status: :see_other,
        alert: "This page changed after you opened it, so we reloaded it and your change wasn’t saved. Make the change again."
    end

    def jump_panel_list_request?
      turbo_frame_request_id == "jump_panel_list"
    end
end
