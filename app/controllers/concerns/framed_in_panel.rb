module FramedInPanel
  extend ActiveSupport::Concern

  included do
    helper_method :framed_in_panel?
  end

  private
    def framed_in_panel?
      request.headers["Sec-Fetch-Dest"] == "iframe" || request.headers["X-Framed-In-Panel"].present?
    end
end
