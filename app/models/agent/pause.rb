class Agent::Pause < ApplicationRecord
  belongs_to :account, default: -> { agent.account }
  belongs_to :agent
  belongs_to :user, optional: true, default: -> { Current.user }
end
