class CreateDecisionRecords < ActiveRecord::Migration[8.1]
  def change
    create_table :decision_verdicts do |t|
      t.references :tool_call, null: false, index: { unique: true }, foreign_key: { to_table: :ruby_llm_tool_calls, on_delete: :cascade }
      t.references :decided_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.text :denial_reason
      t.json :answer
      t.json :argument_edits
      t.timestamps
    end

    create_table :decision_requests do |t|
      t.references :tool_call, null: false, index: { unique: true }, foreign_key: { to_table: :ruby_llm_tool_calls, on_delete: :cascade }
      t.boolean :sensitive, null: false
      t.timestamps
    end

    create_table :chat_unasked_changes do |t|
      t.references :tool_call, null: false, index: { unique: true }, foreign_key: { to_table: :ruby_llm_tool_calls, on_delete: :cascade }
      t.timestamps
    end

    reversible do |dir|
      dir.up do
        execute <<~SQL
          INSERT INTO decision_verdicts (tool_call_id, decided_by_id, denial_reason, answer, argument_edits, created_at, updated_at)
          SELECT id, decided_by_id, denial_reason, answer, argument_edits, updated_at, updated_at FROM ruby_llm_tool_calls
          WHERE decided_by_id IS NOT NULL OR denial_reason IS NOT NULL OR answer IS NOT NULL OR argument_edits IS NOT NULL
        SQL

        execute <<~SQL
          INSERT INTO decision_requests (tool_call_id, sensitive, created_at, updated_at)
          SELECT id, sensitive, created_at, created_at FROM ruby_llm_tool_calls WHERE sensitive IS NOT NULL
        SQL

        execute <<~SQL
          INSERT INTO chat_unasked_changes (tool_call_id, created_at, updated_at)
          SELECT id, created_at, created_at FROM ruby_llm_tool_calls WHERE rehearsed OR changed_without_asking
        SQL
      end

      dir.down do
        execute <<~SQL
          UPDATE ruby_llm_tool_calls SET decided_by_id = decision_verdicts.decided_by_id, denial_reason = decision_verdicts.denial_reason,
            answer = decision_verdicts.answer, argument_edits = decision_verdicts.argument_edits
          FROM decision_verdicts WHERE decision_verdicts.tool_call_id = ruby_llm_tool_calls.id
        SQL

        execute <<~SQL
          UPDATE ruby_llm_tool_calls SET sensitive = decision_requests.sensitive
          FROM decision_requests WHERE decision_requests.tool_call_id = ruby_llm_tool_calls.id
        SQL

        execute <<~SQL
          UPDATE ruby_llm_tool_calls SET rehearsed = chats.rehearsal, changed_without_asking = NOT chats.rehearsal
          FROM chat_unasked_changes, messages, chats
          WHERE chat_unasked_changes.tool_call_id = ruby_llm_tool_calls.id AND messages.id = ruby_llm_tool_calls.message_id AND chats.id = messages.chat_id
        SQL
      end
    end
  end
end
