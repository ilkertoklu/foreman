class MoveProjectGuestsIntoProjectAccesses < ActiveRecord::Migration[8.1]
  def up
    execute <<~SQL
      INSERT OR IGNORE INTO project_accesses (project_id, user_id, created_at, updated_at)
      SELECT project_id, user_id, CURRENT_TIMESTAMP, CURRENT_TIMESTAMP FROM project_guests
    SQL
    drop_table :project_guests
  end

  def down
    create_table :project_guests do |t|
      t.references :project, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.index %i[ project_id user_id ], unique: true
    end

    execute <<~SQL
      INSERT INTO project_guests (project_id, user_id)
      SELECT project_id, user_id FROM project_accesses WHERE user_id IN (SELECT id FROM users WHERE role = 'guest')
    SQL
    execute "DELETE FROM project_accesses WHERE user_id IN (SELECT id FROM users WHERE role = 'guest')"
  end
end
