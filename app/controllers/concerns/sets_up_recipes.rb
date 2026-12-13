module SetsUpRecipes
  include ConnectionAuthorizing, RecipeInProgress

  private
    def set_recipe_setup
      @recipe_setup = Agent::RecipeSetup.new(Current.user, params[:recipe_id], picks: tool_picks)
    end

    def back_to_setup_url
      new_agents_recipe_setup_url(@recipe_setup.key, tools: @recipe_setup.picks, project_id: @project&.id)
    end

    def tool_picks
      params.fetch(:tools, {}).permit(*Agent::Recipe::SLOTS.keys).to_h
    end

    def recipe_answers
      params.fetch(:agent, {}).permit(:time_of_day, :day_of_week, watch_preset_inputs: Agent::WATCH_PRESET_INPUTS)
    end

    def connect_missing_tool(setup, then_to:, trying: false)
      tool = setup.missing_tools.first

      if tool.needs_form?
        keep_recipe_in_progress setup, recipe_answers unless trying
        redirect_to connections_path(service: tool.key, anchor: "integration_#{tool.key}")
      else
        keep_recipe_in_progress setup, recipe_answers, trying: trying
        send_to_authorize Current.user.connections.create!(integration_key: tool.key), then_to: then_to
      end
    end
end
