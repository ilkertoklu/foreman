class StyleguidesController < ApplicationController
  disallow_account_scope
  allow_unauthenticated_access

  def show
    Styleguide.draw do |styleguide|
      @styleguide = styleguide
      render
    end
  end
end
