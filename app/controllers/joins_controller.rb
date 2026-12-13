class JoinsController < ApplicationController
  disallow_account_scope
  before_action :set_account
  before_action :redirect_members
  before_action :refuse_former_guests

  def show
    @name = Current.identity.last_used_name
  end

  def create
    @account.join(Current.identity, name: params[:name].to_s)
    redirect_to root_url(script_name: @account.slug)
  rescue ActiveRecord::RecordInvalid => invalid
    @name, @error = params[:name], invalid.record.errors.full_messages.to_sentence
    render :show, status: :unprocessable_content
  end

  private
    def set_account
      @account = Account.find_by!(join_code: params[:join_code])
    end

    def redirect_members
      redirect_to root_url(script_name: @account.slug) if @account.users.active.exists?(identity: Current.identity)
    end

    def refuse_former_guests
      redirect_to session_menu_url, alert: "You were invited to #{@account.name} as a guest. To get back in, ask an account owner to invite you again." if @account.guest?(Current.identity)
    end
end
