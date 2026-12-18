class RemoveDecisionColumnsFromRubyLlmToolCalls < ActiveRecord::Migration[8.1]
  # SQLite rebuilds the table to drop a column, and only with foreign keys off, impossible inside a transaction,
  # does dropping the old copy spare the rows that cascade from it.
  disable_ddl_transaction!

  def change
    remove_reference :ruby_llm_tool_calls, :decided_by, type: :integer, index: true, foreign_key: { to_table: :users, on_delete: :nullify }
    remove_column :ruby_llm_tool_calls, :denial_reason, :text
    remove_column :ruby_llm_tool_calls, :answer, :json
    remove_column :ruby_llm_tool_calls, :argument_edits, :json
    remove_column :ruby_llm_tool_calls, :sensitive, :boolean
    remove_column :ruby_llm_tool_calls, :rehearsed, :boolean, default: false, null: false
    remove_column :ruby_llm_tool_calls, :changed_without_asking, :boolean, default: false, null: false
  end
end
