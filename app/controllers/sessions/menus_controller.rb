class Sessions::MenusController < ApplicationController
  disallow_account_scope

  def show
    @accounts = Current.identity.accounts.alphabetically

    case @accounts.size
    when 0 then redirect_to new_signup_path
    when 1 then redirect_to root_url(script_name: @accounts.first.slug)
    end
  end
end
