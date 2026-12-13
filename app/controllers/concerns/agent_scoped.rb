module AgentScoped
  extend ActiveSupport::Concern

  included do
    before_action :set_agent
  end

  class_methods do
    def allow_readers
      skip_before_action :set_agent
      before_action -> { @agent = Current.user.accessible_agents.find(params[:agent_id]) }
    end

    def also_managed_by_account_owners
      skip_before_action :set_agent
      before_action -> { @agent = Agent.managed_by(Current.user).find(params[:agent_id]) }
    end
  end

  private
    def set_agent
      @agent = Current.user.agents.find(params[:agent_id])
    end
end
