class LowercaseAgentTokens < ActiveRecord::Migration[8.1]
  def change
    up_only { execute "UPDATE agents SET token = lower(token)" }
  end
end
