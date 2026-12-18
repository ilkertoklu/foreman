class CreateChatPinsAndArchivals < ActiveRecord::Migration[8.1]
  def change
    create_table :chat_pins do |t|
      t.references :chat, null: false, index: { unique: true }, foreign_key: { on_delete: :cascade }
      t.references :creator, foreign_key: { to_table: :users, on_delete: :nullify }
      t.timestamps
    end

    create_table :chat_archivals do |t|
      t.references :chat, null: false, index: { unique: true }, foreign_key: { on_delete: :cascade }
      t.references :creator, foreign_key: { to_table: :users, on_delete: :nullify }
      t.timestamps
    end

    reversible do |dir|
      dir.up do
        execute "INSERT INTO chat_pins (chat_id, created_at, updated_at) SELECT id, pinned_at, pinned_at FROM chats WHERE pinned_at IS NOT NULL"
        execute "INSERT INTO chat_archivals (chat_id, created_at, updated_at) SELECT id, archived_at, archived_at FROM chats WHERE archived_at IS NOT NULL"
      end

      dir.down do
        execute "UPDATE chats SET pinned_at = chat_pins.created_at FROM chat_pins WHERE chat_pins.chat_id = chats.id"
        execute "UPDATE chats SET archived_at = chat_archivals.created_at FROM chat_archivals WHERE chat_archivals.chat_id = chats.id"
      end
    end
  end
end
