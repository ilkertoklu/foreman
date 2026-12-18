class RemoveAllowedToolNamesFromChats < ActiveRecord::Migration[8.1]
  # SQLite rebuilds the table to drop a column, and only with foreign keys off, impossible inside a transaction,
  # does dropping the old copy spare the rows that cascade from it.
  disable_ddl_transaction!

  def change
    remove_column :chats, :allowed_tool_names, :json, default: [], null: false
  end
end
