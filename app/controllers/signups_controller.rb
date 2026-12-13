class SignupsController < ApplicationController
  disallow_account_scope
  rate_limit to: 5, within: 1.hour, only: :create, by: -> { Current.identity&.id },
    with: -> { redirect_to session_menu_path, alert: "You’ve created too many accounts in a short time. Try again in a little while." }

  before_action :set_recipe

  def new
    accounts = Current.identity.accounts
    @first_account = accounts.none?

    if @recipe && accounts.one?
      redirect_to new_agents_recipe_setup_url(@recipe.key, script_name: accounts.first.slug)
    else
      @name = Current.identity.last_used_name
      @recipe_accounts = accounts.alphabetically if @recipe
    end
  end

  def create
    account = Account.create_with_owner(name: signup_params[:account_name], owner_identity: Current.identity, owner_name: signup_params.fetch(:name) { Current.identity.last_used_name })
    redirect_to @recipe ? new_agents_recipe_setup_url(@recipe.key, script_name: account.slug) : root_url(script_name: account.slug)
  rescue ActiveRecord::RecordInvalid => invalid
    @first_account = Current.identity.accounts.none?
    @name, @account_name = signup_params.values_at(:name, :account_name)
    @errors = invalid.record.errors
    @field_errors = { (invalid.record.is_a?(Account) ? :account_name : :name) => @errors.full_messages_for(:name).to_sentence }.compact_blank
    render :new, status: :unprocessable_content
  end

  private
    def set_recipe
      @recipe = Agent::Recipe.find_by(key: params[:recipe])
    end

    def signup_params
      params.expect(signup: [ :name, :account_name ])
    end
end
