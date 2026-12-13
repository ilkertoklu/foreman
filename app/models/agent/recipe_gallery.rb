class Agent::RecipeGallery
  PICKS_FOR_YOU = 3
  PICKS_PER_CATEGORY = 3

  attr_reader :user, :category

  def initialize(user, category: nil)
    @user = user
    @category = category.presence_in([ "all", *Agent::Recipe::CATEGORIES.keys ])
  end

  def for_you
    Agent::RecipeSetup.to_try_for(user).first(PICKS_FOR_YOU)
  end

  def agents_made?
    return @agents_made if defined?(@agents_made)
    @agents_made = user.agents.exists?
  end

  def categories
    Agent::Recipe.categories
  end

  def shown_categories
    category == "all" ? categories : categories.select { it.key == category }
  end

  def setups_in(category)
    setups.select { it.recipe.category == category }
  end

  def picks_in(category)
    setups_in(category).first(PICKS_PER_CATEGORY)
  end

  def count
    setups.size
  end

  private
    def setups
      @setups ||= Agent::RecipeSetup.all_for(user)
    end
end
