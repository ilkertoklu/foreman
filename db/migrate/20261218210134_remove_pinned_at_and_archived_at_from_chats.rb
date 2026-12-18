class RemovePinnedAtAndArchivedAtFromChats < ActiveRecord::Migration[8.1]
  # SQLite rebuilds the table to drop a column, and only with foreign keys off, impossible inside a transaction,
  # does dropping the old copy spare the rows that cascade from it.
  disable_ddl_transaction!

  def change
    remove_index :chats, %i[ creator_id pinned_at ], where: "pinned_at IS NOT NULL"
    remove_column :chats, :pinned_at, :datetime
    remove_column :chats, :archived_at, :datetime
  end
end
