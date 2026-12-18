class RenameAgentPausesUserToCreator < ActiveRecord::Migration[8.1]
  def change
    rename_column :agent_pauses, :user_id, :creator_id
  end
end
