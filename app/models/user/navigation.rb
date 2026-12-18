module User::Navigation
  extend ActiveSupport::Concern

  def navigation_names_stream(accounts: identity.memberships.map(&:account), projects: projects_in_navigation, agents: agents_in_navigation, sent_at: SendOrder.now)
    ApplicationController.renderer.new(script_name: account.slug).render partial: "layouts/navigation_names", formats: [ :turbo_stream ],
      locals: { viewer: self, accounts: accounts, projects: projects, agents: agents, sent_at: sent_at }
  end

  def navigation_names_version
    accounts = identity.memberships.map { [ :account, it.account_id, it.account.name ] }
    projects = projects_in_navigation.pluck(:id, :name).map { [ :project, *it ] }
    agents = agents_in_navigation.pluck(:id, :name).map { [ :agent, *it ] }
    Digest::SHA256.hexdigest((accounts + projects + agents).to_json)
  end

  private
    def projects_in_navigation
      guest? ? Project.none : visible_projects
    end

    def agents_in_navigation
      guest? ? Agent.none : accessible_agents
    end
end
