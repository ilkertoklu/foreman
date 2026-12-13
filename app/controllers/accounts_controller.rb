class AccountsController < ApplicationController
  include Autosave

  require_owner

  before_action :set_account_apart_from_page_header, only: %i[ edit update ]

  def edit
  end

  def update
    @sent_fields = account_params.keys

    autosave @account.update(account_params) do |saved|
      if saved
        redirect_to edit_account_path, notice: "Updated the account."
      else
        render :edit, status: :unprocessable_content
      end
    end
  end

  def destroy
    if params[:confirmation].to_s.squish == Current.account.name.squish
      Current.account.incinerate_later
      redirect_to session_menu_url(script_name: ""), notice: "#{Current.account.name} and everything in it are being deleted."
    else
      respond_to do |format|
        format.turbo_stream { render status: :unprocessable_content }
        format.html { redirect_to edit_account_path(anchor: "account_deletion"), alert: "The name you typed doesn’t match the account’s name, so the account wasn’t deleted." }
      end
    end
  end

  private
    def set_account_apart_from_page_header
      @account = Account.find(Current.account.id)
    end

    def account_params
      params.expect(account: [ :name, :member_credit_budget,
        :changes_disabled, :allow_everything_enabled, :web_search_enabled, :code_execution_enabled ])
    end
end
