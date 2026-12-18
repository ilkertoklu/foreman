# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_18_210134) do
  create_table "accounts", force: :cascade do |t|
    t.string "name", null: false
    t.bigint "external_id", null: false
    t.string "join_code", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "credits_exhausted_notified_at"
    t.decimal "member_credit_budget", precision: 16, scale: 6
    t.boolean "web_search_enabled", default: false, null: false
    t.text "instructions"
    t.boolean "allow_everything_enabled", default: false, null: false
    t.boolean "changes_disabled", default: false, null: false
    t.boolean "code_execution_enabled", default: true, null: false
    t.string "default_model"
    t.index ["external_id"], name: "index_accounts_on_external_id", unique: true
    t.index ["join_code"], name: "index_accounts_on_join_code", unique: true
  end

  create_table "action_mailbox_inbound_emails", force: :cascade do |t|
    t.integer "status", default: 0, null: false
    t.string "message_id", null: false
    t.string "message_checksum", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["message_id", "message_checksum"], name: "index_action_mailbox_inbound_emails_uniqueness", unique: true
  end

  create_table "active_storage_attachments", force: :cascade do |t|
    t.string "name", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.bigint "blob_id", null: false
    t.datetime "created_at", null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.string "service_name", null: false
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "agent_approvers", force: :cascade do |t|
    t.integer "agent_id", null: false
    t.integer "user_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["agent_id", "user_id"], name: "index_agent_approvers_on_agent_id_and_user_id", unique: true
    t.index ["user_id"], name: "index_agent_approvers_on_user_id"
  end

  create_table "agent_pauses", force: :cascade do |t|
    t.integer "account_id", null: false
    t.integer "agent_id", null: false
    t.integer "creator_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_agent_pauses_on_account_id"
    t.index ["agent_id"], name: "index_agent_pauses_on_agent_id", unique: true
    t.index ["creator_id"], name: "index_agent_pauses_on_creator_id"
  end

  create_table "agent_pins", force: :cascade do |t|
    t.integer "agent_id", null: false
    t.integer "user_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["agent_id", "user_id"], name: "index_agent_pins_on_agent_id_and_user_id", unique: true
    t.index ["user_id"], name: "index_agent_pins_on_user_id"
  end

  create_table "agents", force: :cascade do |t|
    t.integer "account_id", null: false
    t.integer "creator_id", null: false
    t.string "name", null: false
    t.text "instructions", null: false
    t.string "model"
    t.string "trigger", default: "manual", null: false
    t.string "schedule"
    t.datetime "next_run_at"
    t.string "token", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "frequency", default: "weekdays", null: false
    t.string "time_of_day", default: "09:00", null: false
    t.integer "day_of_week", default: 1, null: false
    t.integer "last_run_id"
    t.text "recipients"
    t.integer "project_id"
    t.json "watch", default: {}, null: false
    t.datetime "watched_at"
    t.string "watch_error"
    t.boolean "accepts_addresses", default: false, null: false
    t.json "watched_keys"
    t.integer "day_of_month", default: 1, null: false
    t.integer "interval_minutes", default: 30, null: false
    t.boolean "web_search", default: false, null: false
    t.integer "proposal_id"
    t.string "notify", default: "when_needed", null: false
    t.string "delivery", default: "email", null: false
    t.integer "watch_connection_id"
    t.index ["account_id", "creator_id"], name: "index_agents_on_account_id_and_creator_id"
    t.index ["creator_id"], name: "index_agents_on_creator_id"
    t.index ["last_run_id"], name: "index_agents_on_last_run_id"
    t.index ["project_id"], name: "index_agents_on_project_id"
    t.index ["proposal_id"], name: "index_agents_on_proposal_id", unique: true
    t.index ["token"], name: "index_agents_on_token", unique: true
    t.index ["trigger", "next_run_at"], name: "index_agents_on_trigger_and_next_run_at"
    t.index ["watch_connection_id"], name: "index_agents_on_watch_connection_id"
  end

  create_table "agents_connections", id: false, force: :cascade do |t|
    t.integer "agent_id", null: false
    t.integer "connection_id", null: false
    t.index ["agent_id", "connection_id"], name: "index_agents_connections_on_agent_id_and_connection_id", unique: true
    t.index ["connection_id"], name: "index_agents_connections_on_connection_id"
  end

  create_table "chat_archivals", force: :cascade do |t|
    t.integer "chat_id", null: false
    t.integer "creator_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["chat_id"], name: "index_chat_archivals_on_chat_id", unique: true
    t.index ["creator_id"], name: "index_chat_archivals_on_creator_id"
  end

  create_table "chat_guest_shares", force: :cascade do |t|
    t.integer "chat_id", null: false
    t.integer "creator_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["chat_id"], name: "index_chat_guest_shares_on_chat_id", unique: true
    t.index ["creator_id"], name: "index_chat_guest_shares_on_creator_id"
  end

  create_table "chat_pins", force: :cascade do |t|
    t.integer "chat_id", null: false
    t.integer "creator_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["chat_id"], name: "index_chat_pins_on_chat_id", unique: true
    t.index ["creator_id"], name: "index_chat_pins_on_creator_id"
  end

  create_table "chat_unasked_changes", force: :cascade do |t|
    t.integer "tool_call_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["tool_call_id"], name: "index_chat_unasked_changes_on_tool_call_id", unique: true
  end

  create_table "chats", force: :cascade do |t|
    t.bigint "ruby_llm_model_id", null: false
    t.boolean "cancelled", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "account_id", null: false
    t.integer "creator_id", null: false
    t.string "title"
    t.string "status", default: "idle", null: false
    t.integer "agent_id"
    t.string "trigger"
    t.integer "project_id"
    t.boolean "rehearsal", default: false, null: false
    t.boolean "web_search", default: false, null: false
    t.string "claim_token"
    t.datetime "claimed_until"
    t.string "reply_error"
    t.integer "forked_from_id"
    t.string "thinking_effort"
    t.json "trial"
    t.integer "main_chat_id"
    t.string "permission_mode", default: "ask", null: false
    t.index ["account_id", "creator_id", "updated_at"], name: "index_chats_on_account_id_and_creator_id_and_updated_at"
    t.index ["agent_id", "created_at"], name: "index_chats_on_agent_id_and_created_at"
    t.index ["agent_id"], name: "index_chats_waiting_by_agent", where: "status = 'waiting_for_approval'"
    t.index ["claimed_until"], name: "index_chats_on_claimed_until", where: "claim_token IS NOT NULL"
    t.index ["creator_id", "updated_at"], name: "index_chats_on_conversations_by_creator", where: "trigger IS NULL"
    t.index ["creator_id", "updated_at"], name: "index_chats_on_creator_id_and_updated_at"
    t.index ["creator_id"], name: "index_chats_waiting_by_creator", where: "status = 'waiting_for_approval'"
    t.index ["forked_from_id", "creator_id"], name: "index_chats_on_forked_from_id_and_creator_id"
    t.index ["main_chat_id"], name: "index_chats_on_main_chat_id"
    t.index ["project_id", "updated_at"], name: "index_chats_on_project_id_and_updated_at"
    t.index ["ruby_llm_model_id"], name: "index_chats_on_ruby_llm_model_id"
    t.index ["status"], name: "index_chats_responding", where: "status = 'responding'"
  end

  create_table "connections", force: :cascade do |t|
    t.integer "account_id", null: false
    t.integer "user_id", null: false
    t.string "integration_key", null: false
    t.string "name"
    t.string "url"
    t.text "access_token"
    t.string "status", default: "pending", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "broken_at"
    t.string "failure"
    t.json "tool_titles", default: {}, null: false
    t.string "signed_in_as"
    t.text "microsoft_credentials"
    t.index ["account_id", "user_id"], name: "index_connections_on_account_id_and_user_id"
    t.index ["user_id", "integration_key"], name: "index_connections_on_user_and_connected_integration", unique: true, where: "status = 'connected' AND integration_key != 'custom'"
    t.index ["user_id"], name: "index_connections_on_user_id"
  end

  create_table "credit_charges", force: :cascade do |t|
    t.integer "account_id", null: false
    t.integer "usage_id"
    t.integer "chat_id"
    t.decimal "amount", precision: 16, scale: 6, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "user_id"
    t.index ["account_id", "created_at"], name: "index_credit_charges_on_account_id_and_created_at"
    t.index ["account_id", "usage_id"], name: "index_credit_charges_on_account_id_and_usage_id"
    t.index ["chat_id"], name: "index_credit_charges_on_chat_id"
    t.index ["usage_id"], name: "index_credit_charges_on_usage_id", unique: true
    t.index ["user_id"], name: "index_credit_charges_on_user_id"
  end

  create_table "credit_grants", force: :cascade do |t|
    t.integer "account_id", null: false
    t.integer "purchase_id"
    t.string "source", null: false
    t.decimal "amount", precision: 16, scale: 6, null: false
    t.decimal "remaining", precision: 16, scale: 6, null: false
    t.datetime "expires_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "expires_at"], name: "index_credit_grants_on_account_id_and_expires_at"
    t.index ["purchase_id"], name: "index_credit_grants_on_purchase_id"
  end

  create_table "decision_requests", force: :cascade do |t|
    t.integer "tool_call_id", null: false
    t.boolean "sensitive", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["tool_call_id"], name: "index_decision_requests_on_tool_call_id", unique: true
  end

  create_table "decision_snoozes", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "tool_call_id", null: false
    t.datetime "snoozed_until", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["tool_call_id", "user_id"], name: "index_decision_snoozes_on_tool_call_id_and_user_id", unique: true
    t.index ["user_id"], name: "index_decision_snoozes_on_user_id"
  end

  create_table "decision_verdicts", force: :cascade do |t|
    t.integer "tool_call_id", null: false
    t.integer "creator_id"
    t.text "denial_reason"
    t.json "answer"
    t.json "argument_edits"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["creator_id"], name: "index_decision_verdicts_on_creator_id"
    t.index ["tool_call_id"], name: "index_decision_verdicts_on_tool_call_id", unique: true
  end

  create_table "document_templates", force: :cascade do |t|
    t.integer "account_id", null: false
    t.string "owner_type", null: false
    t.integer "owner_id", null: false
    t.integer "creator_id"
    t.string "kind", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_document_templates_on_account_id"
    t.index ["creator_id"], name: "index_document_templates_on_creator_id"
    t.index ["owner_type", "owner_id", "kind"], name: "index_document_templates_on_owner_type_and_owner_id_and_kind", unique: true
  end

  create_table "identities", force: :cascade do |t|
    t.string "email_address", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "trial_claimed_at"
    t.string "microsoft_tenant_id"
    t.string "microsoft_user_id"
    t.index ["email_address"], name: "index_identities_on_email_address", unique: true
    t.index ["microsoft_tenant_id", "microsoft_user_id"], name: "index_identities_on_microsoft_tenant_id_and_microsoft_user_id", unique: true
  end

  create_table "magic_links", force: :cascade do |t|
    t.integer "identity_id", null: false
    t.string "code", null: false
    t.string "purpose", default: "sign_in", null: false
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "failed_attempts", default: 0, null: false
    t.index ["code"], name: "index_magic_links_on_code", unique: true
    t.index ["expires_at"], name: "index_magic_links_on_expires_at"
    t.index ["identity_id"], name: "index_magic_links_on_identity_id"
  end

  create_table "memories", force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "chat_id"
    t.string "tool_call_id"
    t.string "content", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["chat_id"], name: "index_memories_on_chat_id"
    t.index ["user_id"], name: "index_memories_on_user_id"
  end

  create_table "message_feedbacks", force: :cascade do |t|
    t.integer "message_id", null: false
    t.integer "user_id", null: false
    t.string "rating", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["message_id", "user_id"], name: "index_message_feedbacks_on_message_id_and_user_id", unique: true
    t.index ["user_id"], name: "index_message_feedbacks_on_user_id"
  end

  create_table "messages", force: :cascade do |t|
    t.bigint "chat_id", null: false
    t.string "role", null: false
    t.text "content"
    t.boolean "cache_until_here", default: false, null: false
    t.string "cache_ttl"
    t.text "thinking_text"
    t.text "thinking_signature"
    t.json "citations"
    t.json "server_tool_calls"
    t.json "raw_content"
    t.json "raw_reasoning"
    t.string "finish_reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.json "sources"
    t.string "phase"
    t.text "continuation"
    t.index ["chat_id"], name: "index_messages_on_chat_id"
  end

  create_table "phones", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "number"
    t.string "link_code"
    t.datetime "link_code_expires_at"
    t.datetime "last_message_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["link_code"], name: "index_phones_on_link_code", unique: true
    t.index ["number"], name: "index_phones_on_number", unique: true
    t.index ["user_id"], name: "index_phones_on_user_id", unique: true
  end

  create_table "project_accesses", force: :cascade do |t|
    t.integer "project_id", null: false
    t.integer "user_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["project_id", "user_id"], name: "index_project_accesses_on_project_id_and_user_id", unique: true
    t.index ["user_id"], name: "index_project_accesses_on_user_id"
  end

  create_table "projects", force: :cascade do |t|
    t.integer "account_id", null: false
    t.integer "creator_id"
    t.string "name", null: false
    t.text "description"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "chats_count", default: 0, null: false
    t.text "instructions"
    t.integer "instructions_author_id"
    t.boolean "all_access", default: true, null: false
    t.boolean "hq", default: false, null: false
    t.index ["account_id"], name: "index_projects_on_account_id"
    t.index ["account_id"], name: "index_projects_on_account_id_hq", unique: true, where: "hq"
    t.index ["creator_id"], name: "index_projects_on_creator_id"
    t.index ["instructions_author_id"], name: "index_projects_on_instructions_author_id"
  end

  create_table "purchases", force: :cascade do |t|
    t.integer "account_id", null: false
    t.integer "user_id", null: false
    t.string "kind", null: false
    t.string "plan_key"
    t.integer "seats"
    t.integer "amount_cents", null: false
    t.string "status", default: "pending", null: false
    t.string "gateway"
    t.string "gateway_reference"
    t.datetime "paid_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "created_at"], name: "index_purchases_on_account_id_and_created_at"
    t.index ["user_id"], name: "index_purchases_on_user_id"
  end

  create_table "push_subscriptions", force: :cascade do |t|
    t.integer "user_id", null: false
    t.string "endpoint", null: false
    t.string "p256dh_key", null: false
    t.string "auth_key", null: false
    t.string "user_agent"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "session_id"
    t.index ["endpoint"], name: "index_push_subscriptions_on_endpoint"
    t.index ["session_id"], name: "index_push_subscriptions_on_session_id"
    t.index ["user_id", "endpoint"], name: "index_push_subscriptions_on_user_id_and_endpoint", unique: true
  end

  create_table "ruby_llm_batches", force: :cascade do |t|
    t.string "provider_batch_id", null: false
    t.string "provider", null: false
    t.string "status", null: false
    t.string "raw_status"
    t.boolean "completed", default: false, null: false
    t.string "chat_type"
    t.string "batch_protocol"
    t.json "chat_ids", default: []
    t.json "request_counts"
    t.json "reported_cost"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["provider", "provider_batch_id"], name: "index_ruby_llm_batches_on_provider_and_provider_batch_id", unique: true
    t.index ["status"], name: "index_ruby_llm_batches_on_status"
  end

  create_table "ruby_llm_chat_files", force: :cascade do |t|
    t.string "chat_type", null: false
    t.bigint "chat_id", null: false
    t.string "owner_type"
    t.bigint "owner_id"
    t.string "path", null: false
    t.string "content_type"
    t.bigint "byte_size"
    t.string "digest"
    t.text "text"
    t.string "read_digest"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["chat_type", "chat_id", "path"], name: "index_ruby_llm_chat_files_on_chat_type_and_chat_id_and_path"
    t.index ["owner_type", "owner_id"], name: "index_ruby_llm_chat_files_on_owner_type_and_owner_id"
  end

  create_table "ruby_llm_mcp_credentials", force: :cascade do |t|
    t.string "owner_type"
    t.bigint "owner_id"
    t.string "key", null: false
    t.text "data"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_ruby_llm_mcp_credentials_on_key", unique: true
    t.index ["owner_type", "owner_id"], name: "index_ruby_llm_mcp_credentials_on_owner"
  end

  create_table "ruby_llm_models", force: :cascade do |t|
    t.string "model_id", null: false
    t.string "name", null: false
    t.string "provider", null: false
    t.string "family"
    t.datetime "model_created_at"
    t.integer "context_window"
    t.integer "max_output_tokens"
    t.date "knowledge_cutoff"
    t.datetime "unlisted_at"
    t.json "modalities", default: {}
    t.json "capabilities", default: []
    t.json "pricing", default: {}
    t.json "metadata", default: {}
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["family"], name: "index_ruby_llm_models_on_family"
    t.index ["provider", "model_id"], name: "index_ruby_llm_models_on_provider_and_model_id", unique: true
    t.index ["provider"], name: "index_ruby_llm_models_on_provider"
  end

  create_table "ruby_llm_provider_files", force: :cascade do |t|
    t.string "blob_key", null: false
    t.string "provider", null: false
    t.string "account", null: false
    t.text "file_id", null: false
    t.datetime "expires_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["blob_key", "provider", "account"], name: "index_ruby_llm_provider_files_uniqueness", unique: true
  end

  create_table "ruby_llm_queued_messages", force: :cascade do |t|
    t.string "chat_type", null: false
    t.bigint "chat_id", null: false
    t.string "sender_type"
    t.bigint "sender_id"
    t.text "content"
    t.boolean "steer", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["chat_type", "chat_id"], name: "index_ruby_llm_queued_messages_on_chat_type_and_chat_id"
    t.index ["sender_type", "sender_id"], name: "index_ruby_llm_queued_messages_on_sender_type_and_sender_id"
  end

  create_table "ruby_llm_tool_calls", force: :cascade do |t|
    t.string "message_type", null: false
    t.bigint "message_id", null: false
    t.string "result_type"
    t.bigint "result_id"
    t.string "tool_call_id", null: false
    t.string "name", null: false
    t.text "thought_signature"
    t.string "approval"
    t.boolean "remote", default: false, null: false
    t.json "arguments", default: {}
    t.json "mcp_state"
    t.json "mcp_result"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "provider_call_id"
    t.string "namespace"
    t.datetime "claimed_until"
    t.index ["message_type", "message_id"], name: "index_ruby_llm_tool_calls_on_message_type_and_message_id"
    t.index ["name"], name: "index_ruby_llm_tool_calls_on_name"
    t.index ["result_type", "result_id"], name: "index_ruby_llm_tool_calls_on_result_type_and_result_id"
    t.index ["tool_call_id"], name: "index_ruby_llm_tool_calls_on_tool_call_id", unique: true
  end

  create_table "ruby_llm_usages", force: :cascade do |t|
    t.string "chat_type"
    t.bigint "chat_id"
    t.string "message_type"
    t.bigint "message_id"
    t.string "owner_type"
    t.bigint "owner_id"
    t.string "operation", null: false
    t.string "provider", null: false
    t.string "model", null: false
    t.string "status", null: false
    t.integer "input_tokens"
    t.integer "output_tokens"
    t.integer "cache_read_tokens"
    t.integer "cache_write_tokens"
    t.integer "thinking_tokens"
    t.json "server_tool_use"
    t.decimal "input_cost", precision: 16, scale: 10
    t.decimal "output_cost", precision: 16, scale: 10
    t.decimal "cache_read_cost", precision: 16, scale: 10
    t.decimal "cache_write_cost", precision: 16, scale: 10
    t.decimal "thinking_cost", precision: 16, scale: 10
    t.decimal "total_cost", precision: 16, scale: 10
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "workflow_id"
    t.string "workflow_name"
    t.string "workflow_step_id"
    t.string "workflow_step_name"
    t.integer "characters"
    t.decimal "audio_seconds", precision: 16, scale: 6
    t.integer "search_units"
    t.decimal "characters_cost", precision: 16, scale: 10
    t.decimal "audio_seconds_cost", precision: 16, scale: 10
    t.decimal "search_units_cost", precision: 16, scale: 10
    t.index ["chat_type", "chat_id"], name: "index_ruby_llm_usages_on_chat_type_and_chat_id"
    t.index ["message_type", "message_id"], name: "index_ruby_llm_usages_on_message_type_and_message_id"
    t.index ["owner_type", "owner_id", "created_at"], name: "idx_on_owner_type_owner_id_created_at_b39f103160"
    t.index ["status"], name: "index_ruby_llm_usages_on_status"
    t.index ["workflow_id"], name: "index_ruby_llm_usages_on_workflow_id"
    t.check_constraint "operation IN ('chat', 'embedding', 'moderation', 'image', 'speech', 'transcription', 'ocr', 'rerank', 'judgment', 'video', 'research', 'code_execution')"
    t.check_constraint "status IN ('pending', 'succeeded', 'failed', 'cancelled')"
  end

  create_table "sessions", force: :cascade do |t|
    t.integer "identity_id", null: false
    t.string "user_agent"
    t.string "ip_address"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["identity_id"], name: "index_sessions_on_identity_id"
  end

  create_table "subscriptions", force: :cascade do |t|
    t.integer "account_id", null: false
    t.string "plan_key", null: false
    t.integer "seats", null: false
    t.datetime "current_period_end", null: false
    t.datetime "canceled_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "renewal_attempted_for"
    t.index ["account_id"], name: "index_subscriptions_on_account_id", unique: true
    t.index ["current_period_end"], name: "index_subscriptions_on_current_period_end"
  end

  create_table "teams_conversations", force: :cascade do |t|
    t.integer "identity_id", null: false
    t.integer "user_id", null: false
    t.integer "chat_id"
    t.string "conversation_id", null: false
    t.string "service_url", null: false
    t.string "reply_to_id"
    t.boolean "awaiting_reply", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["chat_id"], name: "index_teams_conversations_on_chat_id"
    t.index ["conversation_id", "identity_id"], name: "index_teams_conversations_on_conversation_id_and_identity_id", unique: true
    t.index ["identity_id"], name: "index_teams_conversations_on_identity_id"
    t.index ["user_id"], name: "index_teams_conversations_on_user_id"
  end

  create_table "teams_place_channels", force: :cascade do |t|
    t.integer "teams_place_id", null: false
    t.string "channel_id", null: false
    t.string "name", null: false
    t.integer "agent_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["agent_id"], name: "index_teams_place_channels_on_agent_id"
    t.index ["teams_place_id", "channel_id"], name: "index_teams_place_channels_on_teams_place_id_and_channel_id", unique: true
  end

  create_table "teams_places", force: :cascade do |t|
    t.integer "account_id", null: false
    t.string "tenant_id", null: false
    t.string "name", null: false
    t.integer "agent_id"
    t.integer "added_by_id"
    t.integer "question_id"
    t.boolean "answers_other_companies", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_teams_places_on_account_id", unique: true
    t.index ["added_by_id"], name: "index_teams_places_on_added_by_id"
    t.index ["agent_id"], name: "index_teams_places_on_agent_id"
    t.index ["question_id"], name: "index_teams_places_on_question_id"
    t.index ["tenant_id"], name: "index_teams_places_on_tenant_id", unique: true
  end

  create_table "teams_threads", force: :cascade do |t|
    t.integer "teams_place_id", null: false
    t.integer "chat_id"
    t.string "conversation_id", null: false
    t.string "service_url", null: false
    t.string "reply_to_id"
    t.boolean "awaiting_reply", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["chat_id"], name: "index_teams_threads_on_chat_id"
    t.index ["teams_place_id", "conversation_id"], name: "index_teams_threads_on_teams_place_id_and_conversation_id", unique: true
  end

  create_table "users", force: :cascade do |t|
    t.integer "account_id", null: false
    t.integer "identity_id", null: false
    t.string "name", null: false
    t.string "role", default: "member", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "deactivated_at"
    t.text "instructions"
    t.boolean "push_decisions", default: true, null: false
    t.boolean "push_chat_finished", default: false, null: false
    t.boolean "push_run_failed", default: true, null: false
    t.datetime "decisions_pushed_at"
    t.boolean "single_key_shortcuts", default: true, null: false
    t.datetime "first_agent_skipped_at"
    t.index ["account_id", "identity_id"], name: "index_users_on_account_id_and_identity_id", unique: true
    t.index ["identity_id"], name: "index_users_on_identity_id"
  end

  create_table "whatsapp_conversations", force: :cascade do |t|
    t.integer "chat_id", null: false
    t.integer "phone_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["chat_id"], name: "index_whatsapp_conversations_on_chat_id", unique: true
    t.index ["phone_id"], name: "index_whatsapp_conversations_on_phone_id"
  end

  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "agent_approvers", "agents", on_delete: :cascade
  add_foreign_key "agent_approvers", "users", on_delete: :cascade
  add_foreign_key "agent_pauses", "accounts"
  add_foreign_key "agent_pauses", "agents"
  add_foreign_key "agent_pauses", "users", column: "creator_id", on_delete: :nullify
  add_foreign_key "agent_pins", "agents", on_delete: :cascade
  add_foreign_key "agent_pins", "users", on_delete: :cascade
  add_foreign_key "agents", "accounts"
  add_foreign_key "agents", "chats", column: "last_run_id", on_delete: :nullify
  add_foreign_key "agents", "connections", column: "watch_connection_id", on_delete: :nullify
  add_foreign_key "agents", "projects", on_delete: :nullify
  add_foreign_key "agents", "ruby_llm_tool_calls", column: "proposal_id", on_delete: :nullify
  add_foreign_key "agents", "users", column: "creator_id"
  add_foreign_key "agents_connections", "agents", on_delete: :cascade
  add_foreign_key "agents_connections", "connections", on_delete: :cascade
  add_foreign_key "chat_archivals", "chats", on_delete: :cascade
  add_foreign_key "chat_archivals", "users", column: "creator_id", on_delete: :nullify
  add_foreign_key "chat_guest_shares", "chats", on_delete: :cascade
  add_foreign_key "chat_guest_shares", "users", column: "creator_id", on_delete: :nullify
  add_foreign_key "chat_pins", "chats", on_delete: :cascade
  add_foreign_key "chat_pins", "users", column: "creator_id", on_delete: :nullify
  add_foreign_key "chat_unasked_changes", "ruby_llm_tool_calls", column: "tool_call_id", on_delete: :cascade
  add_foreign_key "chats", "accounts"
  add_foreign_key "chats", "agents"
  add_foreign_key "chats", "chats", column: "main_chat_id"
  add_foreign_key "chats", "projects", on_delete: :nullify
  add_foreign_key "chats", "ruby_llm_models"
  add_foreign_key "chats", "users", column: "creator_id"
  add_foreign_key "connections", "accounts"
  add_foreign_key "connections", "users"
  add_foreign_key "credit_charges", "accounts"
  add_foreign_key "credit_charges", "chats", on_delete: :nullify
  add_foreign_key "credit_charges", "ruby_llm_usages", column: "usage_id", on_delete: :nullify
  add_foreign_key "credit_charges", "users", on_delete: :nullify
  add_foreign_key "credit_grants", "accounts"
  add_foreign_key "credit_grants", "purchases"
  add_foreign_key "decision_requests", "ruby_llm_tool_calls", column: "tool_call_id", on_delete: :cascade
  add_foreign_key "decision_snoozes", "ruby_llm_tool_calls", column: "tool_call_id", on_delete: :cascade
  add_foreign_key "decision_snoozes", "users", on_delete: :cascade
  add_foreign_key "decision_verdicts", "ruby_llm_tool_calls", column: "tool_call_id", on_delete: :cascade
  add_foreign_key "decision_verdicts", "users", column: "creator_id", on_delete: :nullify
  add_foreign_key "document_templates", "accounts"
  add_foreign_key "document_templates", "users", column: "creator_id", on_delete: :nullify
  add_foreign_key "magic_links", "identities"
  add_foreign_key "memories", "chats", on_delete: :nullify
  add_foreign_key "memories", "users", on_delete: :cascade
  add_foreign_key "message_feedbacks", "messages", on_delete: :cascade
  add_foreign_key "message_feedbacks", "users", on_delete: :cascade
  add_foreign_key "messages", "chats"
  add_foreign_key "phones", "users", on_delete: :cascade
  add_foreign_key "project_accesses", "projects", on_delete: :cascade
  add_foreign_key "project_accesses", "users", on_delete: :cascade
  add_foreign_key "projects", "accounts"
  add_foreign_key "projects", "users", column: "creator_id", on_delete: :nullify
  add_foreign_key "projects", "users", column: "instructions_author_id", on_delete: :nullify
  add_foreign_key "purchases", "accounts"
  add_foreign_key "purchases", "users"
  add_foreign_key "push_subscriptions", "sessions", on_delete: :cascade
  add_foreign_key "push_subscriptions", "users", on_delete: :cascade
  add_foreign_key "sessions", "identities"
  add_foreign_key "subscriptions", "accounts"
  add_foreign_key "teams_conversations", "chats", on_delete: :nullify
  add_foreign_key "teams_conversations", "identities", on_delete: :cascade
  add_foreign_key "teams_conversations", "users", on_delete: :cascade
  add_foreign_key "teams_place_channels", "agents", on_delete: :cascade
  add_foreign_key "teams_place_channels", "teams_places", on_delete: :cascade
  add_foreign_key "teams_places", "accounts", on_delete: :cascade
  add_foreign_key "teams_places", "agents", on_delete: :nullify
  add_foreign_key "teams_places", "chats", column: "question_id", on_delete: :nullify
  add_foreign_key "teams_places", "users", column: "added_by_id", on_delete: :nullify
  add_foreign_key "teams_threads", "chats", on_delete: :nullify
  add_foreign_key "teams_threads", "teams_places", on_delete: :cascade
  add_foreign_key "users", "accounts"
  add_foreign_key "users", "identities"
  add_foreign_key "whatsapp_conversations", "chats", on_delete: :cascade
  add_foreign_key "whatsapp_conversations", "phones", on_delete: :cascade

  # Virtual tables defined in this database.
  # Note that virtual tables may not work with other database engines. Be careful if changing database.
  create_virtual_table "message_terms", "fts5", ["account", "terms", "content=''", "contentless_delete=1", "tokenize='trigram remove_diacritics 1'"]
end
