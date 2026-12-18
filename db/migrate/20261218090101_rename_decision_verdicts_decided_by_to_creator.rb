class RenameDecisionVerdictsDecidedByToCreator < ActiveRecord::Migration[8.1]
  def change
    rename_column :decision_verdicts, :decided_by_id, :creator_id
  end
end
