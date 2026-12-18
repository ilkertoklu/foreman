class ManifestsController < ApplicationController
  skip_before_action :require_account
  allow_unauthenticated_access
  skip_before_action :keep_guests_out

  def show
  end
end
