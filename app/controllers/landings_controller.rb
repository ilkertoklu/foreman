class LandingsController < ApplicationController
  disallow_account_scope
  allow_unauthenticated_access

  def show
    @membership = Current.identity.membership_to_resume(last_account) if authenticated?
  end
end
