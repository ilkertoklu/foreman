module RecipeInProgress
  CONTINUES_BY_ITSELF_WITHIN = 30.minutes

  private
    def keep_recipe_in_progress(setup, answers, trying: false)
      session[:recipe_in_progress] = {
        "recipe" => setup.key, "picks" => setup.picks, "answers" => answers.to_h,
        "tools_missing" => setup.missing_tools.size, "trying" => trying, "kept_at" => Time.current.to_i
      }
    end

    def answers_kept_for(setup)
      recipe_in_progress(setup).to_h.fetch("answers", {})
    end

    def starts_by_itself?(setup)
      tool_connected_since_kept?(setup) && !recipe_in_progress(setup)["trying"] && setup.missing_tools.none?
    end

    def tries_by_itself?(setup)
      tool_connected_since_kept?(setup) && recipe_in_progress(setup)["trying"]
    end

    def forget_recipe_in_progress
      session.delete(:recipe_in_progress)
    end

    def recipe_in_progress(setup)
      kept = session[:recipe_in_progress].to_h
      kept if kept["recipe"] == setup.key && kept["picks"] == setup.picks && Time.at(kept["kept_at"].to_i) > CONTINUES_BY_ITSELF_WITHIN.ago
    end

    def tool_connected_since_kept?(setup)
      kept = recipe_in_progress(setup)
      kept.present? && setup.missing_tools.size < kept["tools_missing"].to_i
    end
end
