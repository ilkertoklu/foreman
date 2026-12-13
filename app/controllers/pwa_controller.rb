class PwaController < ApplicationController
  skip_before_action :require_account
  allow_unauthenticated_access
  skip_before_action :keep_guests_out

  def manifest
    render template: "pwa/manifest", layout: false
  end
end
