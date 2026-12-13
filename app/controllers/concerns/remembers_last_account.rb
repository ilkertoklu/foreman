module RemembersLastAccount
  extend ActiveSupport::Concern

  included do
    before_action :remember_last_account, if: -> { Current.user }
  end

  private
    def remember_last_account
      external_id = Current.account.external_id.to_s
      cookies.permanent[:last_account] = external_id unless cookies[:last_account] == external_id
    end

    def last_account
      cookies[:last_account]
    end
end
