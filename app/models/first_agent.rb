class FirstAgent
  ROLES = {
    "software" => { name: "Software", recipes: %w[ standup_note pending_reviews stale_issues merge_request_review ] },
    "marketing" => { name: "Marketing", recipes: %w[ competitor_week campaign_performance inbox_triage morning_briefing ] },
    "sales" => { name: "Sales", recipes: %w[ stale_deals customer_meeting_prep unanswered_emails email_reply_drafts new_lead_research ] },
    "founder" => { name: "Running the company", recipes: %w[ morning_briefing inbox_triage meeting_request_slots contract_renewals weekly_team_update ] },
    "support" => { name: "Support", recipes: %w[ support_reply_drafts jira_issue_triage bad_conversations help_center_gaps ] },
    "other" => { name: "Something else", recipes: %w[ inbox_triage email_reply_drafts morning_briefing daily_plan tomorrows_calendar ] }
  }.freeze

  PICKS_PER_ROLE = 4
  STEPS = 3

  attr_reader :user, :role, :recipe_key

  def self.recipes_for(role)
    ROLES.fetch(role)[:recipes].map { Agent::Recipe.find(it) }
  end

  def initialize(user, role: nil, recipe: nil)
    @user = user
    @role = role.presence_in(ROLES.keys)
    @recipe_key = recipe.presence_in(ROLES.values.flat_map { it[:recipes] })
  end

  def step
    if recipe_key then 3
    elsif role then 2
    else 1
    end
  end

  def on_last_step?
    step == STEPS
  end

  def picks
    role ? self.class.recipes_for(role).select { connectable?(it) }.first(PICKS_PER_ROLE) : []
  end

  def recipe
    setup&.recipe
  end

  def setup
    @setup ||= setup_for(recipe_key) if recipe_key
  end

  delegate :tools, :missing_tools, :agent, :asks_for_a_day?, :watch_inputs, to: :setup

  def tools_of(recipe)
    setup_for(recipe.key).tools
  end

  private
    def connectable?(recipe)
      setup_for(recipe.key).slots.all? { it.options.any? }
    end

    def setup_for(key)
      Agent::RecipeSetup.new(user, key, connected: connected_keys)
    end

    def connected_keys
      @connected_keys ||= user.available_connections.pluck(:integration_key)
    end
end
