class Agent::Pin < ApplicationRecord
  belongs_to :agent
  belongs_to :user
end
