class Agents::RecipesController < ApplicationController
  include ProjectScoped

  project_optional

  def index
    @gallery = Agent::RecipeGallery.new(Current.user, category: params[:category])
    @connections = Current.user.available_connections.alphabetically
  end
end
