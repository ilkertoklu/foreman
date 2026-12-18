class RenameAgentKeepersToAgentApprovers < ActiveRecord::Migration[8.1]
  def change
    rename_table :agent_keepers, :agent_approvers
  end
end
