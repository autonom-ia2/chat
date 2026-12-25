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

ActiveRecord::Schema[8.0].define(version: 2026_12_25_093000) do
  # These extensions should be enabled to support this database
  enable_extension "pg_catalog.plpgsql"
  enable_extension "pg_stat_statements"
  enable_extension "pg_trgm"
  enable_extension "pgcrypto"
  enable_extension "vector"

  create_table "access_tokens", force: :cascade do |t|
    t.string "owner_type"
    t.bigint "owner_id"
    t.string "token"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["owner_type", "owner_id"], name: "index_access_tokens_on_owner_type_and_owner_id"
    t.index ["token"], name: "index_access_tokens_on_token", unique: true
  end

  create_table "account_email_oauth_apps", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "provider", null: false
    t.text "client_id"
    t.text "client_secret"
    t.string "redirect_uri"
    t.jsonb "settings", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "provider"], name: "index_account_email_oauth_apps_on_account_id_and_provider", unique: true
  end

  create_table "account_saml_settings", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "sso_url"
    t.text "certificate"
    t.string "sp_entity_id"
    t.string "idp_entity_id"
    t.json "role_mappings", default: {}
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "metadata_url"
    t.datetime "metadata_refreshed_at"
    t.index ["account_id"], name: "index_account_saml_settings_on_account_id"
  end

  create_table "account_users", force: :cascade do |t|
    t.bigint "account_id"
    t.bigint "user_id"
    t.integer "role", default: 0
    t.bigint "inviter_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "active_at", precision: nil
    t.integer "availability", default: 0, null: false
    t.boolean "auto_offline", default: true, null: false
    t.bigint "custom_role_id"
    t.bigint "agent_capacity_policy_id"
    t.boolean "integration", default: false, null: false
    t.datetime "ausente_ate"
    t.boolean "accepts_conversations", default: true, null: false
    t.boolean "accepts_calls", default: true, null: false
    t.index ["account_id", "user_id"], name: "uniq_user_id_per_account_id", unique: true
    t.index ["account_id"], name: "index_account_users_on_account_id"
    t.index ["agent_capacity_policy_id"], name: "index_account_users_on_agent_capacity_policy_id"
    t.index ["custom_role_id"], name: "index_account_users_on_custom_role_id"
    t.index ["integration"], name: "index_account_users_on_integration"
    t.index ["user_id"], name: "index_account_users_on_user_id"
  end

  create_table "accounts", id: :serial, force: :cascade do |t|
    t.string "name", null: false
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.integer "locale", default: 0
    t.string "domain", limit: 100
    t.string "support_email", limit: 100
    t.bigint "feature_flags", default: 0, null: false
    t.integer "auto_resolve_duration"
    t.jsonb "limits", default: {}
    t.jsonb "custom_attributes", default: {}
    t.integer "status", default: 0
    t.jsonb "internal_attributes", default: {}, null: false
    t.jsonb "settings", default: {}
    t.bigint "flags", default: 0, null: false
    t.bigint "feature_flags_ext_1", default: 0, null: false
    t.bigint "feature_flags_ext_2", default: 0, null: false
    t.bigint "feature_flags_ext_3", default: 0, null: false
    t.index ["status"], name: "index_accounts_on_status"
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
    t.datetime "created_at", precision: nil, null: false
    t.index ["blob_id"], name: "index_active_storage_attachments_on_blob_id"
    t.index ["record_type", "record_id", "name", "blob_id"], name: "index_active_storage_attachments_uniqueness", unique: true
  end

  create_table "active_storage_blobs", force: :cascade do |t|
    t.string "key", null: false
    t.string "filename", null: false
    t.string "content_type"
    t.text "metadata"
    t.bigint "byte_size", null: false
    t.string "checksum"
    t.datetime "created_at", precision: nil, null: false
    t.string "service_name", null: false
    t.index ["key"], name: "index_active_storage_blobs_on_key", unique: true
  end

  create_table "active_storage_variant_records", force: :cascade do |t|
    t.bigint "blob_id", null: false
    t.string "variation_digest", null: false
    t.index ["blob_id", "variation_digest"], name: "index_active_storage_variant_records_uniqueness", unique: true
  end

  create_table "agent_bot_inboxes", force: :cascade do |t|
    t.integer "inbox_id"
    t.integer "agent_bot_id"
    t.integer "status", default: 0
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "account_id"
  end

  create_table "agent_bots", force: :cascade do |t|
    t.string "name"
    t.string "description"
    t.string "outgoing_url"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "account_id"
    t.integer "bot_type", default: 0
    t.jsonb "bot_config", default: {}
    t.string "secret"
    t.index ["account_id"], name: "index_agent_bots_on_account_id"
  end

  create_table "agent_capacity_policies", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "name", limit: 255, null: false
    t.text "description"
    t.jsonb "exclusion_rules", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_agent_capacity_policies_on_account_id"
  end

  create_table "agent_sessions", force: :cascade do |t|
    t.integer "session_type", null: false
    t.string "subject_type", null: false
    t.bigint "subject_id", null: false
    t.string "result_type"
    t.bigint "result_id"
    t.bigint "account_id", null: false
    t.bigint "assistant_id", null: false
    t.bigint "user_id"
    t.string "llm_model"
    t.float "credits_consumed"
    t.jsonb "faq_ids", default: []
    t.jsonb "document_ids", default: []
    t.jsonb "scenario_ids", default: []
    t.jsonb "run_context", default: {}
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "cited_document_ids", default: [], null: false
    t.jsonb "used_faq_ids", default: [], null: false
    t.index ["account_id", "result_type", "result_id"], name: "idx_on_account_id_result_type_result_id_ca66c00cd7"
    t.index ["account_id", "session_type", "created_at"], name: "idx_on_account_id_session_type_created_at_c20a14bd4e"
    t.index ["account_id", "subject_type", "subject_id"], name: "idx_on_account_id_subject_type_subject_id_6d60963b3d"
    t.index ["account_id"], name: "index_agent_sessions_on_account_id"
    t.index ["assistant_id"], name: "index_agent_sessions_on_assistant_id"
    t.index ["cited_document_ids"], name: "index_agent_sessions_on_cited_document_ids", using: :gin
    t.index ["document_ids"], name: "index_agent_sessions_on_document_ids", using: :gin
    t.index ["used_faq_ids"], name: "index_agent_sessions_on_used_faq_ids", using: :gin
    t.index ["user_id"], name: "index_agent_sessions_on_user_id"
  end

  create_table "ai_provider_credentials", force: :cascade do |t|
    t.string "provider", null: false
    t.text "api_key", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["provider"], name: "index_ai_provider_credentials_on_provider", unique: true
  end

  create_table "applied_slas", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "sla_policy_id", null: false
    t.bigint "conversation_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "sla_status", default: 0
    t.jsonb "metadata", default: {}, null: false
    t.datetime "completed_at"
    t.index ["account_id", "sla_policy_id", "conversation_id"], name: "index_applied_slas_on_account_sla_policy_conversation", unique: true
    t.index ["account_id"], name: "index_applied_slas_on_account_id"
    t.index ["conversation_id"], name: "index_applied_slas_on_conversation_id"
    t.index ["sla_policy_id"], name: "index_applied_slas_on_sla_policy_id"
  end

  create_table "article_embeddings", force: :cascade do |t|
    t.bigint "article_id", null: false
    t.text "term", null: false
    t.vector "embedding", limit: 1536
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["embedding"], name: "index_article_embeddings_on_embedding", using: :ivfflat
  end

  create_table "articles", force: :cascade do |t|
    t.integer "account_id", null: false
    t.integer "portal_id", null: false
    t.integer "category_id"
    t.integer "folder_id"
    t.string "title"
    t.text "description"
    t.text "content"
    t.integer "status"
    t.integer "views"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "author_id"
    t.bigint "associated_article_id"
    t.jsonb "meta", default: {}
    t.string "slug", null: false
    t.integer "position"
    t.string "locale", default: "en", null: false
    t.string "draft_title"
    t.text "draft_content"
    t.index ["account_id"], name: "index_articles_on_account_id"
    t.index ["associated_article_id"], name: "index_articles_on_associated_article_id"
    t.index ["author_id"], name: "index_articles_on_author_id"
    t.index ["category_id"], name: "index_articles_on_category_id"
    t.index ["portal_id"], name: "index_articles_on_portal_id"
    t.index ["slug"], name: "index_articles_on_slug", unique: true
    t.index ["status"], name: "index_articles_on_status"
    t.index ["views"], name: "index_articles_on_views"
  end

  create_table "assignment_policies", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "name", limit: 255, null: false
    t.text "description"
    t.integer "assignment_order", default: 0, null: false
    t.integer "conversation_priority", default: 0, null: false
    t.integer "fair_distribution_limit", default: 100, null: false
    t.integer "fair_distribution_window", default: 3600, null: false
    t.boolean "enabled", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "exclude_older_than_hours", default: 168
    t.index ["account_id", "name"], name: "index_assignment_policies_on_account_id_and_name", unique: true
    t.index ["account_id"], name: "index_assignment_policies_on_account_id"
    t.index ["enabled"], name: "index_assignment_policies_on_enabled"
  end

  create_table "attachments", id: :serial, force: :cascade do |t|
    t.integer "file_type", default: 0
    t.string "external_url"
    t.float "coordinates_lat", default: 0.0
    t.float "coordinates_long", default: 0.0
    t.integer "message_id", null: false
    t.integer "account_id", null: false
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.string "fallback_title"
    t.string "extension"
    t.jsonb "meta", default: {}
    t.index "lower(translate(NORMALIZE((meta ->> 'transcribed_text'::text), NFD), '̧̨̀́̂̃̄̆̇̈̊̋̌'::text, ''::text)) gin_trgm_ops", name: "idx_attachments_transcricao_sem_acento_trgm", using: :gin
    t.index ["account_id"], name: "index_attachments_on_account_id"
    t.index ["message_id"], name: "index_attachments_on_message_id"
  end

  create_table "audits", force: :cascade do |t|
    t.bigint "auditable_id"
    t.string "auditable_type"
    t.bigint "associated_id"
    t.string "associated_type"
    t.bigint "user_id"
    t.string "user_type"
    t.string "username"
    t.string "action"
    t.jsonb "audited_changes"
    t.integer "version", default: 0
    t.string "comment"
    t.string "remote_address"
    t.string "request_uuid"
    t.datetime "created_at", precision: nil
    t.string "city"
    t.string "country"
    t.string "country_code"
    t.index ["associated_type", "associated_id", "created_at"], name: "index_audits_on_associated_and_created_at"
    t.index ["associated_type", "associated_id"], name: "associated_index"
    t.index ["auditable_type", "auditable_id", "version"], name: "auditable_index"
    t.index ["created_at"], name: "index_audits_on_created_at"
    t.index ["request_uuid"], name: "index_audits_on_request_uuid"
    t.index ["user_id", "user_type"], name: "user_index"
  end

  create_table "automation_rule_pending_executions", force: :cascade do |t|
    t.bigint "automation_rule_id", null: false
    t.bigint "conversation_id", null: false
    t.bigint "account_id", null: false
    t.bigint "message_id"
    t.datetime "due_at", null: false
    t.string "episode_key", null: false
    t.integer "status", default: 0, null: false
    t.string "skip_reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_automation_rule_pending_executions_on_account_id"
    t.index ["automation_rule_id", "conversation_id", "episode_key"], name: "uniq_automation_pending_execution_episode", unique: true
    t.index ["automation_rule_id"], name: "index_automation_rule_pending_executions_on_automation_rule_id"
    t.index ["conversation_id"], name: "index_automation_rule_pending_executions_on_conversation_id"
    t.index ["status", "due_at"], name: "index_automation_rule_pending_executions_on_status_and_due_at"
    t.index ["status", "updated_at"], name: "index_automation_pending_executions_on_status_and_updated_at"
  end

  create_table "automation_rules", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "name", null: false
    t.text "description"
    t.string "event_name", null: false
    t.jsonb "conditions", default: "{}", null: false
    t.jsonb "actions", default: "{}", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "active", default: true, null: false
    t.integer "execution_delay"
    t.bigint "monitor_id"
    t.datetime "monitor_event_activated_at"
    t.index ["account_id"], name: "index_automation_rules_on_account_id"
    t.index ["monitor_id"], name: "index_automation_rules_on_monitor_id"
  end

  create_table "autonomia_account_links", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "identity_organization_id", null: false
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_autonomia_account_links_on_account_id"
    t.index ["identity_organization_id"], name: "idx_autonomia_account_links_identity_org", unique: true
  end

  create_table "autonomia_aceites_de_agente", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "plano_id", null: false
    t.bigint "user_id"
    t.string "user_name"
    t.string "agente", null: false
    t.string "acao", null: false
    t.string "de_onde", null: false
    t.integer "preco_mensal_centavos", null: false
    t.string "moeda", null: false
    t.date "cobra_desde"
    t.date "atende_ate"
    t.string "versao_aviso", null: false
    t.text "texto_aviso", null: false
    t.datetime "created_at", null: false
    t.index ["account_id", "agente", "created_at"], name: "idx_autonomia_aceites_de_agente_conta_agente"
    t.index ["plano_id"], name: "idx_autonomia_aceites_de_agente_plano"
  end

  create_table "autonomia_acessos_da_seguradora", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "autonomia_agent_id", null: false
    t.string "seguradora", default: "universal", null: false
    t.text "login"
    t.text "senha"
    t.string "login_dica"
    t.string "estado", default: "nao_conferido", null: false
    t.datetime "conferido_em"
    t.string "motivo"
    t.jsonb "capacidades", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "comissao_percentual", limit: 2
    t.index ["account_id"], name: "index_autonomia_acessos_da_seguradora_on_account_id"
    t.index ["autonomia_agent_id"], name: "index_autonomia_acessos_da_seguradora_on_autonomia_agent_id", unique: true
  end

  create_table "autonomia_agent_build_threads", force: :cascade do |t|
    t.bigint "autonomia_agent_id"
    t.bigint "account_id", null: false
    t.jsonb "messages", default: [], null: false
    t.jsonb "state", default: {}, null: false
    t.string "build_token"
    t.integer "status", default: 0, null: false
    t.bigint "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "status"], name: "index_autonomia_agent_build_threads_on_account_id_and_status"
    t.index ["account_id"], name: "index_autonomia_agent_build_threads_on_account_id"
    t.index ["autonomia_agent_id"], name: "index_autonomia_agent_build_threads_on_autonomia_agent_id"
    t.index ["created_by_id"], name: "index_autonomia_agent_build_threads_on_created_by_id"
  end

  create_table "autonomia_agent_events", force: :cascade do |t|
    t.bigint "autonomia_agent_id", null: false
    t.bigint "account_id", null: false
    t.bigint "conversation_id"
    t.integer "event_type", null: false
    t.float "confidence"
    t.boolean "answered_from_knowledge", default: false, null: false
    t.string "handoff_reason"
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.bigint "message_id"
    t.jsonb "used_entry_ids", default: [], null: false
    t.string "model"
    t.index ["account_id"], name: "index_autonomia_agent_events_on_account_id"
    t.index ["autonomia_agent_id", "created_at"], name: "idx_autonomia_events_agent_created"
    t.index ["autonomia_agent_id", "event_type"], name: "idx_autonomia_events_agent_type"
    t.index ["autonomia_agent_id"], name: "index_autonomia_agent_events_on_autonomia_agent_id"
    t.index ["conversation_id"], name: "idx_autonomia_events_conversation", where: "(conversation_id IS NOT NULL)"
    t.index ["message_id"], name: "idx_autonomia_events_message"
    t.index ["used_entry_ids"], name: "idx_autonomia_events_used_entry_ids", using: :gin
  end

  create_table "autonomia_agent_faq_suggestions", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "autonomia_agent_id", null: false
    t.bigint "conversation_id"
    t.text "question", null: false
    t.text "answer", null: false
    t.integer "status", default: 0, null: false
    t.bigint "reviewed_by_id"
    t.datetime "reviewed_at"
    t.jsonb "source_message_ids", default: [], null: false
    t.string "question_hash", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "idx_autonomia_faq_suggestions_account"
    t.index ["autonomia_agent_id", "question_hash"], name: "idx_autonomia_faq_suggestions_agent_hash"
    t.index ["autonomia_agent_id", "status"], name: "idx_autonomia_faq_suggestions_agent_status"
    t.index ["conversation_id"], name: "idx_autonomia_faq_suggestions_conversation"
  end

  create_table "autonomia_agent_inboxes", force: :cascade do |t|
    t.bigint "autonomia_agent_id", null: false
    t.bigint "inbox_id"
    t.bigint "account_id", null: false
    t.bigint "agent_bot_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "deleted_at"
    t.string "papel", default: "porta", null: false
    t.index ["account_id"], name: "index_autonomia_agent_inboxes_on_account_id"
    t.index ["agent_bot_id"], name: "index_autonomia_agent_inboxes_on_agent_bot_id"
    t.index ["autonomia_agent_id"], name: "index_autonomia_agent_inboxes_on_autonomia_agent_id"
    t.index ["inbox_id", "autonomia_agent_id"], name: "idx_autonomia_agent_inboxes_on_live_inbox_agent_uniq", unique: true, where: "(deleted_at IS NULL)"
    t.index ["inbox_id"], name: "idx_autonomia_agent_inboxes_on_live_porta_uniq", unique: true, where: "(((papel)::text = 'porta'::text) AND (deleted_at IS NULL))"
    t.index ["inbox_id"], name: "index_autonomia_agent_inboxes_on_inbox_id"
  end

  create_table "autonomia_agent_instruction_versions", force: :cascade do |t|
    t.bigint "autonomia_agent_id", null: false
    t.bigint "account_id", null: false
    t.text "instruction", null: false
    t.string "instruction_hash", null: false
    t.string "reason", null: false
    t.bigint "created_by_id"
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "idx_autonomia_instruction_versions_on_account_id"
    t.index ["autonomia_agent_id", "created_at"], name: "idx_autonomia_instruction_versions_agent_created"
    t.index ["autonomia_agent_id"], name: "idx_autonomia_instruction_versions_on_agent_id"
    t.index ["created_by_id"], name: "idx_autonomia_instruction_versions_on_created_by"
  end

  create_table "autonomia_agent_knowledge", force: :cascade do |t|
    t.bigint "autonomia_agent_id", null: false
    t.bigint "account_id", null: false
    t.bigint "source_id"
    t.text "content", null: false
    t.vector "embedding", limit: 1536
    t.integer "status", default: 1, null: false
    t.integer "chunk_index", default: 0, null: false
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.halfvec "embedding_large", limit: 3072
    t.index "to_tsvector('portuguese'::regconfig, content)", name: "index_autonomia_agent_knowledge_on_texto_pt", using: :gin
    t.index ["account_id"], name: "index_autonomia_agent_knowledge_on_account_id"
    t.index ["autonomia_agent_id", "status"], name: "idx_autonomia_knowledge_agent_status"
    t.index ["autonomia_agent_id"], name: "index_autonomia_agent_knowledge_on_autonomia_agent_id"
    t.index ["embedding_large"], name: "idx_autonomia_knowledge_embedding_large", opclass: :halfvec_cosine_ops, using: :hnsw
    t.index ["source_id"], name: "index_autonomia_agent_knowledge_on_source_id"
  end

  create_table "autonomia_agent_sources", force: :cascade do |t|
    t.bigint "autonomia_agent_id", null: false
    t.bigint "account_id", null: false
    t.string "source_type", null: false
    t.string "reference"
    t.string "external_link"
    t.integer "status", default: 0, null: false
    t.string "sync_status"
    t.string "sync_token"
    t.text "error"
    t.jsonb "metadata", default: {}, null: false
    t.datetime "synced_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "quality_score"
    t.string "confidence"
    t.string "review_status"
    t.text "review_summary"
    t.string "review_label"
    t.text "review_reason"
    t.datetime "reviewed_at"
    t.integer "kind", default: 0, null: false
    t.bigint "care_id"
    t.index ["account_id"], name: "index_autonomia_agent_sources_on_account_id"
    t.index ["autonomia_agent_id", "kind"], name: "index_autonomia_agent_sources_on_autonomia_agent_id_and_kind"
    t.index ["autonomia_agent_id", "status"], name: "index_autonomia_agent_sources_on_autonomia_agent_id_and_status"
    t.index ["autonomia_agent_id"], name: "index_autonomia_agent_sources_on_autonomia_agent_id"
    t.index ["care_id"], name: "index_autonomia_agent_sources_on_care_id", where: "(care_id IS NOT NULL)"
  end

  create_table "autonomia_agent_specialists", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "autonomia_agent_id", null: false
    t.string "name", null: false
    t.string "slug", null: false
    t.text "description", null: false
    t.text "instruction", null: false
    t.text "custom_instruction"
    t.boolean "enabled", default: true, null: false
    t.jsonb "tool_slugs", default: [], null: false
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "delegate_agent_id"
    t.index ["account_id", "enabled"], name: "idx_autonomia_agent_specialists_account_enabled"
    t.index ["autonomia_agent_id", "delegate_agent_id"], name: "idx_autonomia_agent_specialists_par_delegate", unique: true, where: "(delegate_agent_id IS NOT NULL)"
    t.index ["autonomia_agent_id", "slug"], name: "idx_autonomia_agent_specialists_agent_slug", unique: true
    t.index ["autonomia_agent_id"], name: "index_autonomia_agent_specialists_on_autonomia_agent_id"
    t.index ["delegate_agent_id"], name: "idx_autonomia_agent_specialists_delegate", where: "(delegate_agent_id IS NOT NULL)"
  end

  create_table "autonomia_agent_tool_runs", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "autonomia_agent_id", null: false
    t.bigint "conversation_id", null: false
    t.bigint "agent_inbox_id"
    t.string "slug", null: false
    t.string "status", default: "pending", null: false
    t.string "execution_key", null: false
    t.jsonb "arguments", default: {}, null: false
    t.jsonb "handle", default: {}, null: false
    t.integer "sequence", default: 0, null: false
    t.integer "delivered_count", default: 0, null: false
    t.integer "attempts", default: 0, null: false
    t.bigint "origin_message_id"
    t.integer "expected_chunks", default: 0, null: false
    t.boolean "notify_customer", default: false, null: false
    t.datetime "expires_at"
    t.string "failure_code"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "faixa", default: "", null: false
    t.bigint "card_id"
    t.bigint "autonomia_agent_tool_id"
    t.index ["account_id", "slug", "created_at"], name: "idx_autonomia_tool_runs_account_slug"
    t.index ["autonomia_agent_tool_id"], name: "idx_autonomia_tool_runs_agent_tool"
    t.index ["conversation_id", "created_at"], name: "idx_autonomia_tool_runs_conversation"
    t.index ["conversation_id", "slug", "faixa"], name: "idx_autonomia_tool_runs_active", unique: true, where: "((status)::text = ANY (ARRAY[('pending'::character varying)::text, ('running'::character varying)::text]))"
    t.index ["execution_key"], name: "idx_autonomia_tool_runs_execution_key", unique: true
  end

  create_table "autonomia_agent_tools", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "autonomia_agent_id", null: false
    t.string "name", null: false
    t.string "slug", null: false
    t.text "description"
    t.boolean "enabled", default: true, null: false
    t.string "http_method", default: "POST", null: false
    t.text "endpoint_url", null: false
    t.jsonb "headers_config", default: [], null: false
    t.text "request_body_template"
    t.jsonb "param_schema", default: [], null: false
    t.jsonb "response_mapping", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "timeout_seconds", default: 30, null: false
    t.string "fonte_pronta"
    t.index ["account_id", "enabled"], name: "index_autonomia_agent_tools_on_account_id_and_enabled"
    t.index ["account_id"], name: "index_autonomia_agent_tools_on_account_id"
    t.index ["autonomia_agent_id", "slug"], name: "idx_autonomia_agent_tools_agent_slug", unique: true
    t.index ["autonomia_agent_id"], name: "index_autonomia_agent_tools_on_autonomia_agent_id"
    t.check_constraint "timeout_seconds > 0", name: "autonomia_agent_tools_timeout_seconds"
  end

  create_table "autonomia_agent_voice_versions", force: :cascade do |t|
    t.bigint "autonomia_agent_id", null: false
    t.bigint "account_id", null: false
    t.string "source_hash", null: false
    t.string "estagio", null: false
    t.string "status", null: false
    t.text "texto"
    t.jsonb "relatorio", default: {}, null: false
    t.string "modelo", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_autonomia_agent_voice_versions_on_account_id"
    t.index ["autonomia_agent_id", "source_hash"], name: "idx_autonomia_voice_versions_agent_hash", unique: true
    t.check_constraint "estagio::text = ANY (ARRAY['e0'::text, 'e1'::text])", name: "autonomia_voice_versions_estagio"
    t.check_constraint "status::text = ANY (ARRAY['valida'::text, 'invalida'::text])", name: "autonomia_voice_versions_status"
  end

  create_table "autonomia_agents", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "name", null: false
    t.string "agent_type", default: "support", null: false
    t.integer "status", default: 0, null: false
    t.integer "mode", default: 0, null: false
    t.text "instruction"
    t.text "scaffold"
    t.text "human_card"
    t.text "greeting"
    t.text "fallback_message"
    t.text "handoff_rule"
    t.jsonb "starter_questions", default: [], null: false
    t.text "tone"
    t.jsonb "config", default: {}, null: false
    t.boolean "enabled", default: false, null: false
    t.bigint "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "actuation", default: 0, null: false
    t.datetime "deleted_at"
    t.bigint "deleted_by_id"
    t.index ["account_id", "actuation"], name: "idx_autonomia_agents_account_actuation"
    t.index ["account_id", "agent_type"], name: "index_autonomia_agents_on_account_id_and_agent_type"
    t.index ["account_id", "deleted_at"], name: "index_autonomia_agents_on_account_id_and_deleted_at"
    t.index ["account_id", "status"], name: "index_autonomia_agents_on_account_id_and_status"
    t.index ["account_id"], name: "index_autonomia_agents_on_account_id"
    t.index ["created_by_id"], name: "index_autonomia_agents_on_created_by_id"
    t.index ["deleted_by_id"], name: "index_autonomia_agents_on_deleted_by_id"
  end

  create_table "autonomia_automacao_campanhas_da_vez", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "automacao_id", null: false
    t.string "ocorrencia", null: false
    t.string "passo", null: false
    t.integer "lotes"
    t.jsonb "lotes_feitos", default: [], null: false
    t.integer "campanha_display_id"
    t.datetime "fechada_em"
    t.datetime "conferir_em"
    t.integer "tentativas", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_autonomia_automacao_campanhas_da_vez_on_account_id"
    t.index ["automacao_id", "ocorrencia", "passo"], name: "idx_autonomia_automacao_campanhas_da_vez_unica", unique: true
  end

  create_table "autonomia_automacao_conversoes", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "antigo_tipo", null: false
    t.bigint "antigo_id", null: false
    t.bigint "definicao_id", null: false
    t.jsonb "estado_antes", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "antigo_tipo", "antigo_id"], name: "idx_autonomia_automacao_conversoes_antiga", unique: true
    t.index ["definicao_id"], name: "index_autonomia_automacao_conversoes_on_definicao_id"
  end

  create_table "autonomia_automacao_execucoes", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "automacao_id", null: false
    t.bigint "versao_id", null: false
    t.string "alvo_type", null: false
    t.bigint "alvo_id", null: false
    t.string "chave_gatilho", null: false
    t.string "cursor"
    t.datetime "due_at"
    t.string "estado", default: "andando", null: false
    t.datetime "finalizada_em"
    t.jsonb "cadeia", default: [], null: false
    t.integer "profundidade", default: 0, null: false
    t.integer "tentativas", default: 0, null: false
    t.datetime "travada_em"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "evento"
    t.jsonb "textos", default: {}, null: false
    t.datetime "repetiu_em"
    t.boolean "paralela", default: false, null: false
    t.index ["account_id"], name: "index_autonomia_automacao_execucoes_on_account_id"
    t.index ["alvo_type", "alvo_id"], name: "index_autonomia_automacao_execucoes_on_alvo"
    t.index ["automacao_id", "alvo_type", "alvo_id", "chave_gatilho"], name: "idx_autonomia_automacao_execucoes_abertas_unica", unique: true, where: "((finalizada_em IS NULL) AND (paralela = false))"
    t.index ["automacao_id", "created_at"], name: "idx_autonomia_automacao_execucoes_historico"
    t.index ["automacao_id", "evento"], name: "idx_autonomia_automacao_execucoes_evento", unique: true, where: "(evento IS NOT NULL)"
    t.index ["automacao_id", "evento"], name: "idx_autonomia_automacao_execucoes_vez", opclass: { evento: :text_pattern_ops }, where: "(evento IS NOT NULL)"
    t.index ["automacao_id"], name: "index_autonomia_automacao_execucoes_on_automacao_id"
    t.index ["due_at"], name: "idx_autonomia_automacao_execucoes_esperando", where: "(finalizada_em IS NULL)"
    t.index ["versao_id"], name: "index_autonomia_automacao_execucoes_on_versao_id"
    t.check_constraint "(estado::text = ANY (ARRAY['concluida'::text, 'falhou'::text, 'interrompida'::text, 'parada'::text, 'do_antigo'::text])) = (finalizada_em IS NOT NULL)", name: "chk_autonomia_automacao_execucoes_finalizada"
  end

  create_table "autonomia_automacao_registros", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "automacao_id", null: false
    t.bigint "execucao_id", null: false
    t.string "passo", null: false
    t.string "resultado", null: false
    t.string "motivo"
    t.jsonb "dados", default: {}, null: false
    t.datetime "created_at", null: false
    t.index ["account_id", "created_at"], name: "idx_autonomia_automacao_registros_esperando", where: "((motivo)::text = 'esperando_resposta'::text)"
    t.index ["account_id"], name: "index_autonomia_automacao_registros_on_account_id"
    t.index ["automacao_id", "created_at"], name: "idx_autonomia_automacao_registros_automacao"
    t.index ["created_at"], name: "index_autonomia_automacao_registros_on_created_at"
    t.index ["execucao_id", "created_at"], name: "idx_autonomia_automacao_registros_execucao"
  end

  create_table "autonomia_automacao_versoes", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "automacao_id", null: false
    t.integer "numero", null: false
    t.jsonb "receita", default: {}, null: false
    t.string "digest", null: false
    t.bigint "autor_id"
    t.datetime "created_at", null: false
    t.index ["account_id"], name: "index_autonomia_automacao_versoes_on_account_id"
    t.index ["automacao_id", "numero"], name: "idx_autonomia_automacao_versoes_numero", unique: true
    t.index ["autor_id"], name: "index_autonomia_automacao_versoes_on_autor_id"
  end

  create_table "autonomia_automacao_versoes_envios", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "automacao_id", null: false
    t.string "passo", null: false
    t.bigint "execucao_id"
    t.string "alvo_type", null: false
    t.bigint "alvo_id", null: false
    t.bigint "contact_id"
    t.integer "versao", null: false
    t.datetime "created_at", null: false
    t.index ["account_id"], name: "index_autonomia_automacao_versoes_envios_on_account_id"
    t.index ["automacao_id", "passo", "versao"], name: "idx_autonomia_automacao_versoes_envios_passo"
    t.index ["contact_id"], name: "index_autonomia_automacao_versoes_envios_on_contact_id"
    t.index ["execucao_id"], name: "index_autonomia_automacao_versoes_envios_on_execucao_id"
  end

  create_table "autonomia_automacao_versoes_vencedoras", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "automacao_id", null: false
    t.string "passo", null: false
    t.integer "vencedora"
    t.string "escolhida_por"
    t.bigint "escolhida_por_user_id"
    t.datetime "escolhida_em"
    t.datetime "teste_desde", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_autonomia_automacao_versoes_vencedoras_on_account_id"
    t.index ["automacao_id", "passo"], name: "idx_autonomia_automacao_vencedoras_passo", unique: true
    t.index ["escolhida_por_user_id"], name: "idx_autonomia_automacao_vencedoras_user"
  end

  create_table "autonomia_automacoes", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "nome", null: false
    t.boolean "ativa", default: false, null: false
    t.string "origem", null: false
    t.bigint "versao_ativa_id"
    t.bigint "ligada_por_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "ligada_em"
    t.integer "segredo_geracao", default: 0, null: false
    t.boolean "bloco", default: false, null: false
    t.index ["account_id", "ativa"], name: "idx_autonomia_automacoes_ligadas"
    t.index ["ligada_por_id"], name: "index_autonomia_automacoes_on_ligada_por_id"
    t.index ["versao_ativa_id"], name: "index_autonomia_automacoes_on_versao_ativa_id"
  end

  create_table "autonomia_cotacoes_de_auto", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "conversation_id", null: false
    t.bigint "autonomia_agent_id", null: false
    t.string "quote_id", null: false
    t.string "chave_do_pedido", null: false
    t.text "dados_pessoais"
    t.jsonb "veiculo", default: {}, null: false
    t.jsonb "condicoes", default: {}, null: false
    t.jsonb "opcoes", default: {}, null: false
    t.jsonb "planos", default: [], null: false
    t.jsonb "gravado", default: {}, null: false
    t.jsonb "pdf", default: {}, null: false
    t.jsonb "proposta"
    t.datetime "expira_em"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_autonomia_cotacoes_de_auto_on_account_id"
    t.index ["autonomia_agent_id"], name: "index_autonomia_cotacoes_de_auto_on_autonomia_agent_id"
    t.index ["conversation_id", "chave_do_pedido"], name: "idx_autonomia_cotacoes_de_auto_pedido"
    t.index ["conversation_id", "id"], name: "index_autonomia_cotacoes_de_auto_on_conversation_id_and_id"
  end

  create_table "autonomia_cotacoes_de_garantia", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "conversation_id", null: false
    t.bigint "autonomia_agent_id", null: false
    t.string "chave_do_pedido", null: false
    t.string "chave_da_garantia", null: false
    t.text "dados_pessoais"
    t.jsonb "cotacao", default: {}, null: false
    t.datetime "expira_em"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_autonomia_cotacoes_de_garantia_on_account_id"
    t.index ["autonomia_agent_id"], name: "index_autonomia_cotacoes_de_garantia_on_autonomia_agent_id"
    t.index ["conversation_id", "chave_do_pedido"], name: "idx_autonomia_cotacoes_de_garantia_pedido"
    t.index ["conversation_id", "id"], name: "index_autonomia_cotacoes_de_garantia_on_conversation_id_and_id"
  end

  create_table "autonomia_cotacoes_de_viagem", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "conversation_id", null: false
    t.bigint "autonomia_agent_id", null: false
    t.string "id_cotacao", null: false
    t.jsonb "pedido", default: {}, null: false
    t.jsonb "planos", default: [], null: false
    t.jsonb "proposta"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_autonomia_cotacoes_de_viagem_on_account_id"
    t.index ["autonomia_agent_id"], name: "index_autonomia_cotacoes_de_viagem_on_autonomia_agent_id"
    t.index ["conversation_id", "id"], name: "index_autonomia_cotacoes_de_viagem_on_conversation_id_and_id"
  end

  create_table "autonomia_decisor_decisoes", force: :cascade do |t|
    t.bigint "decisor_id", null: false
    t.bigint "account_id", null: false
    t.bigint "automation_rule_id"
    t.bigint "conversation_id"
    t.bigint "message_id"
    t.string "resposta"
    t.decimal "certeza", precision: 4, scale: 3
    t.jsonb "campos_extraidos", default: {}, null: false
    t.string "status", null: false
    t.jsonb "esperas", default: [], null: false
    t.jsonb "seguidas", default: [], null: false
    t.text "motivo"
    t.bigint "resolvida_por_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "crm_card_id"
    t.string "gatilho"
    t.index ["account_id", "status", "created_at"], name: "idx_autonomia_decisoes_fila"
    t.index ["automation_rule_id"], name: "index_autonomia_decisor_decisoes_on_automation_rule_id"
    t.index ["conversation_id"], name: "index_autonomia_decisor_decisoes_on_conversation_id"
    t.index ["crm_card_id"], name: "index_autonomia_decisor_decisoes_on_crm_card_id"
    t.index ["decisor_id", "conversation_id", "message_id"], name: "idx_autonomia_decisoes_por_mensagem", unique: true
    t.index ["decisor_id", "crm_card_id", "gatilho"], name: "idx_autonomia_decisoes_por_gatilho", unique: true, where: "(gatilho IS NOT NULL)"
    t.index ["message_id"], name: "index_autonomia_decisor_decisoes_on_message_id"
    t.index ["resolvida_por_id"], name: "index_autonomia_decisor_decisoes_on_resolvida_por_id"
  end

  create_table "autonomia_decisores", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "nome", null: false
    t.text "pergunta", null: false
    t.text "instrucoes"
    t.jsonb "respostas", default: [], null: false
    t.jsonb "exemplos", default: [], null: false
    t.jsonb "campos", default: [], null: false
    t.decimal "certeza_minima", precision: 3, scale: 2, default: "0.8", null: false
    t.integer "perguntas_count", default: 0, null: false
    t.integer "duvidas_count", default: 0, null: false
    t.integer "correcoes_count", default: 0, null: false
    t.datetime "ultima_pergunta_em"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "leituras", default: [], null: false
    t.bigint "salvo_por_id"
    t.index ["account_id", "nome"], name: "index_autonomia_decisores_on_account_id_and_nome", unique: true
    t.index ["salvo_por_id"], name: "index_autonomia_decisores_on_salvo_por_id"
  end

  create_table "autonomia_desempenho_fichas", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "sujeito_type", null: false
    t.bigint "sujeito_id", null: false
    t.integer "versao", null: false
    t.json "catalogo", null: false
    t.json "configuracao", null: false
    t.json "referencias", null: false
    t.text "chave_de_leitura"
    t.string "instrucao_hash"
    t.string "lote", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "sujeito_type", "sujeito_id", "versao"], name: "idx_autonomia_desempenho_fichas_versao", unique: true
    t.check_constraint "sujeito_type::text = ANY ('{agente,robo}'::text[])", name: "autonomia_desempenho_fichas_sujeito"
  end

  create_table "autonomia_desempenho_leituras", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "sujeito_type", null: false
    t.bigint "sujeito_id", null: false
    t.bigint "conversation_id", null: false
    t.datetime "lida_ate_em", null: false
    t.integer "versao_ficha", null: false
    t.string "status", null: false
    t.string "lote", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "sujeito_type", "sujeito_id", "conversation_id"], name: "idx_autonomia_desempenho_leituras_conversa", unique: true
    t.index ["conversation_id"], name: "index_autonomia_desempenho_leituras_on_conversation_id"
    t.check_constraint "status::text = ANY ('{lida,lida_em_parte,minima,nao_lida}'::text[])", name: "autonomia_desempenho_leituras_status"
    t.check_constraint "sujeito_type::text = ANY ('{agente,robo}'::text[])", name: "autonomia_desempenho_leituras_sujeito"
  end

  create_table "autonomia_desempenho_procuras", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "sujeito_type", null: false
    t.bigint "sujeito_id", null: false
    t.bigint "conversation_id", null: false
    t.integer "ordem", null: false
    t.datetime "inicio_em", null: false
    t.datetime "fim_em", null: false
    t.integer "versao_ficha", null: false
    t.boolean "teste", default: false, null: false
    t.string "pedido_id"
    t.string "tema_id"
    t.string "resultado_id"
    t.string "qualidade_id"
    t.string "origem_id"
    t.string "quem_id"
    t.string "anuncio_id"
    t.string "marcos", default: [], null: false, array: true
    t.string "motivo_ids", default: [], null: false, array: true
    t.string "regra_ids", default: [], null: false, array: true
    t.boolean "perda_evitavel", default: false, null: false
    t.boolean "precisava_pessoa", default: false, null: false
    t.boolean "teve_pessoa", default: false, null: false
    t.jsonb "dados", default: {}, null: false
    t.string "lote", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "sujeito_id", "inicio_em"], name: "idx_autonomia_desempenho_procuras_inicio"
    t.index ["account_id", "sujeito_type", "sujeito_id", "conversation_id", "ordem"], name: "idx_autonomia_desempenho_procuras_ordem", unique: true
    t.index ["conversation_id"], name: "index_autonomia_desempenho_procuras_on_conversation_id"
    t.check_constraint "sujeito_type::text = ANY ('{agente,robo}'::text[])", name: "autonomia_desempenho_procuras_sujeito"
  end

  create_table "autonomia_desempenho_recomendacoes", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "sujeito_type", null: false
    t.bigint "sujeito_id", null: false
    t.string "periodo", null: false
    t.date "inicio", null: false
    t.date "fim", null: false
    t.integer "versao_ficha", null: false
    t.jsonb "cartoes", default: [], null: false
    t.datetime "gerada_em", null: false
    t.string "lote", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "sujeito_type", "sujeito_id", "periodo"], name: "idx_autonomia_desempenho_recomendacoes_periodo", unique: true
    t.check_constraint "periodo::text = ANY ('{7,30,90,tudo}'::text[])", name: "autonomia_desempenho_recomendacoes_periodo"
    t.check_constraint "sujeito_type::text = ANY ('{agente,robo}'::text[])", name: "autonomia_desempenho_recomendacoes_sujeito"
  end

  create_table "autonomia_desempenho_rodadas", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "sujeito_type", null: false
    t.bigint "sujeito_id", null: false
    t.datetime "corte_em", null: false
    t.datetime "piso_em", null: false
    t.datetime "iniciada_em", null: false
    t.datetime "terminada_em"
    t.string "status", null: false
    t.integer "conversas_lidas", default: 0, null: false
    t.integer "conversas_pendentes", default: 0, null: false
    t.datetime "pendente_desde"
    t.decimal "custo_usd", precision: 12, scale: 6, default: "0.0", null: false
    t.string "lote", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "sujeito_id", "iniciada_em"], name: "idx_autonomia_desempenho_rodadas_inicio"
    t.check_constraint "status::text = ANY ('{rodando,ok,teto,sem_ia,chave_recusada,erro}'::text[])", name: "autonomia_desempenho_rodadas_status"
    t.check_constraint "sujeito_type::text = ANY ('{agente,robo}'::text[])", name: "autonomia_desempenho_rodadas_sujeito"
  end

  create_table "autonomia_emissoes_de_garantia", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "conversation_id"
    t.bigint "cotacao_id"
    t.string "chave_da_garantia", null: false
    t.string "estado", null: false
    t.string "tentativa", null: false
    t.datetime "tentada_em", null: false
    t.integer "parcelas", null: false
    t.jsonb "proposta", default: {}, null: false
    t.string "certificado"
    t.string "erro"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "aceite", default: {}, null: false
    t.jsonb "entregas", default: {}, null: false
    t.datetime "conferida_em"
    t.datetime "avisada_em"
    t.datetime "concluida_em"
    t.date "vence_em"
    t.jsonb "lembrete", default: {}, null: false
    t.index ["account_id", "chave_da_garantia"], name: "idx_autonomia_emissoes_de_garantia_unica", unique: true
    t.index ["conversation_id"], name: "index_autonomia_emissoes_de_garantia_on_conversation_id"
    t.index ["cotacao_id"], name: "index_autonomia_emissoes_de_garantia_on_cotacao_id"
  end

  create_table "autonomia_ferramentas_premium_consultas", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "autonomia_agent_id"
    t.string "fonte", null: false
    t.string "consulta", null: false
    t.string "dataset", null: false
    t.date "dia", null: false
    t.string "resultado", null: false
    t.string "cobranca", null: false
    t.boolean "do_cache", default: false, null: false
    t.integer "numero"
    t.decimal "custo", precision: 10, scale: 4, default: "0.0", null: false
    t.decimal "preco", precision: 10, scale: 4, default: "0.0", null: false
    t.string "motivo"
    t.string "id_na_fonte"
    t.bigint "tool_run_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "created_at"], name: "idx_premium_consultas_em_andamento", where: "((resultado)::text = 'em_andamento'::text)"
    t.index ["account_id", "fonte", "dia"], name: "idx_premium_consultas_conta_fonte_dia"
    t.index ["dia"], name: "idx_premium_consultas_dia"
    t.index ["tool_run_id"], name: "idx_premium_consultas_tool_run", unique: true
  end

  create_table "autonomia_ferramentas_premium_saldos", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "fonte", null: false
    t.date "mes", null: false
    t.integer "contadas", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "fonte", "mes"], name: "idx_premium_saldos_conta_fonte_mes", unique: true
  end

  create_table "autonomia_ferramentas_prontas_acessos", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "fonte", null: false
    t.string "chave", null: false
    t.integer "limite_diario"
    t.datetime "cortada_em"
    t.string "motivo_do_corte"
    t.bigint "incluida_por_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "fonte"], name: "idx_prontas_acessos_conta_fonte", unique: true
    t.index ["chave"], name: "idx_prontas_acessos_chave", unique: true
  end

  create_table "autonomia_ferramentas_prontas_usos", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "fonte", null: false
    t.date "dia", null: false
    t.integer "consultas", default: 0, null: false
    t.integer "do_cache", default: 0, null: false
    t.integer "pela_reserva", default: 0, null: false
    t.integer "nao_encontradas", default: 0, null: false
    t.integer "sem_resposta", default: 0, null: false
    t.integer "recusadas", default: 0, null: false
    t.jsonb "motivos", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "fonte", "dia"], name: "idx_prontas_usos_conta_fonte_dia", unique: true
  end

  create_table "autonomia_guide_avisos", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id", null: false
    t.string "chave", null: false
    t.string "estado", default: "novo", null: false
    t.string "gravidade", default: "info", null: false
    t.jsonb "sinal", default: {}, null: false
    t.text "texto", null: false
    t.bigint "turno_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "user_id", "estado"], name: "idx_on_account_id_user_id_estado_2683fc518f"
    t.index ["chave"], name: "index_autonomia_guide_avisos_on_chave", unique: true
    t.index ["created_at"], name: "index_autonomia_guide_avisos_on_created_at"
    t.index ["turno_id"], name: "index_autonomia_guide_avisos_on_turno_id"
    t.index ["user_id"], name: "index_autonomia_guide_avisos_on_user_id"
  end

  create_table "autonomia_guide_changes", force: :cascade do |t|
    t.bigint "execution_id", null: false
    t.integer "passo", null: false
    t.integer "ordem", null: false
    t.string "tabela", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.string "operacao", null: false
    t.jsonb "antes", default: {}, null: false
    t.jsonb "depois", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["execution_id", "ordem"], name: "index_autonomia_guide_changes_on_execution_id_and_ordem"
    t.index ["execution_id"], name: "index_autonomia_guide_changes_on_execution_id"
  end

  create_table "autonomia_guide_conversations", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id", null: false
    t.string "titulo", limit: 120, default: "", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "resumo_texto"
    t.bigint "resumo_ate_turno_id"
    t.jsonb "resumo_acesso"
    t.index ["account_id", "user_id", "updated_at"], name: "idx_autonomia_guide_conversations_dono"
    t.index ["user_id"], name: "index_autonomia_guide_conversations_on_user_id"
  end

  create_table "autonomia_guide_executions", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id", null: false
    t.jsonb "passos", default: [], null: false
    t.jsonb "pendencias", default: [], null: false
    t.datetime "expira_em", null: false
    t.datetime "desfeita_em"
    t.bigint "desfeita_por_id"
    t.jsonb "relatorio_desfazer", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "task_id"
    t.jsonb "jobs", default: {}, null: false
    t.index ["account_id", "user_id", "created_at"], name: "idx_autonomia_guide_executions_dono"
    t.index ["account_id"], name: "index_autonomia_guide_executions_on_account_id"
    t.index ["desfeita_por_id"], name: "index_autonomia_guide_executions_on_desfeita_por_id"
    t.index ["expira_em"], name: "index_autonomia_guide_executions_on_expira_em"
    t.index ["task_id"], name: "index_autonomia_guide_executions_on_task_id"
    t.index ["user_id"], name: "index_autonomia_guide_executions_on_user_id"
  end

  create_table "autonomia_guide_memorias", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id"
    t.string "texto", limit: 200, null: false
    t.bigint "autor_id", null: false
    t.bigint "turno_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "chave", limit: 40
    t.string "fonte", limit: 20, default: "pessoa", null: false
    t.datetime "conferida_em"
    t.index ["account_id", "chave"], name: "index_autonomia_guide_memorias_on_fato", unique: true, where: "((user_id IS NULL) AND (chave IS NOT NULL))"
    t.index ["account_id", "user_id"], name: "index_autonomia_guide_memorias_on_account_id_and_user_id"
    t.index ["turno_id"], name: "index_autonomia_guide_memorias_on_turno_id"
    t.index ["user_id"], name: "index_autonomia_guide_memorias_on_user_id"
  end

  create_table "autonomia_guide_reviews", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id", null: false
    t.bigint "turno_id"
    t.string "status", null: false
    t.string "titulo", null: false
    t.text "pedido", null: false
    t.jsonb "selecao", default: {}, null: false
    t.jsonb "ids", default: [], null: false
    t.integer "limite", default: 0, null: false
    t.integer "posicao", default: 0, null: false
    t.integer "lidas", default: 0, null: false
    t.integer "falhas", default: 0, null: false
    t.integer "falhas_seguidas", default: 0, null: false
    t.jsonb "resultados", default: [], null: false
    t.decimal "custo", precision: 12, scale: 6, default: "0.0", null: false
    t.string "motivo"
    t.datetime "batimento_em"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "status"], name: "index_autonomia_guide_reviews_on_account_id_and_status"
    t.index ["account_id", "user_id"], name: "idx_autonomia_guide_reviews_uma_andando", unique: true, where: "((status)::text = ANY (ARRAY[('na_fila'::character varying)::text, ('rodando'::character varying)::text]))"
    t.index ["batimento_em"], name: "idx_autonomia_guide_reviews_batimento", where: "((status)::text = ANY (ARRAY[('na_fila'::character varying)::text, ('rodando'::character varying)::text]))"
    t.index ["turno_id"], name: "index_autonomia_guide_reviews_on_turno_id"
    t.index ["user_id"], name: "index_autonomia_guide_reviews_on_user_id"
  end

  create_table "autonomia_guide_task_items", force: :cascade do |t|
    t.bigint "task_id", null: false
    t.string "record_type", null: false
    t.bigint "record_id", null: false
    t.integer "posicao", null: false
    t.string "status", default: "pendente", null: false
    t.string "erro"
    t.string "escolha"
    t.decimal "certeza", precision: 4, scale: 3
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["task_id", "posicao"], name: "index_autonomia_guide_task_items_on_task_id_and_posicao"
    t.index ["task_id", "record_type", "record_id"], name: "idx_autonomia_guide_task_items_ref", unique: true
  end

  create_table "autonomia_guide_tasks", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id", null: false
    t.bigint "turno_id"
    t.string "status", null: false
    t.string "descricao", null: false
    t.jsonb "receita", default: {}, null: false
    t.string "receita_digest"
    t.integer "total", default: 0, null: false
    t.integer "feitos", default: 0, null: false
    t.integer "falhas", default: 0, null: false
    t.integer "pulados", default: 0, null: false
    t.integer "lotes", default: 0, null: false
    t.integer "lote_tamanho", default: 25, null: false
    t.jsonb "amostra", default: [], null: false
    t.jsonb "canario", default: {}, null: false
    t.jsonb "relatorio", default: {}, null: false
    t.decimal "custo_estimado", precision: 12, scale: 6, default: "0.0", null: false
    t.decimal "custo", precision: 12, scale: 6, default: "0.0", null: false
    t.decimal "teto_custo", precision: 12, scale: 6, default: "0.0", null: false
    t.integer "jev_estimado", default: 0, null: false
    t.integer "tempo_estimado", default: 0, null: false
    t.string "motivo_pausa"
    t.datetime "batimento_em"
    t.datetime "mensagens_conferidas_ate"
    t.datetime "expira_em", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "status"], name: "index_autonomia_guide_tasks_on_account_id_and_status"
    t.index ["expira_em"], name: "index_autonomia_guide_tasks_on_expira_em"
    t.index ["turno_id"], name: "index_autonomia_guide_tasks_on_turno_id"
    t.index ["user_id"], name: "index_autonomia_guide_tasks_on_user_id"
  end

  create_table "autonomia_guide_turns", force: :cascade do |t|
    t.bigint "conversation_id", null: false
    t.bigint "account_id", null: false
    t.bigint "user_id", null: false
    t.uuid "pedido_id", null: false
    t.text "pergunta", default: "", null: false
    t.jsonb "anexos", default: [], null: false
    t.string "tela"
    t.string "status", default: "pending", null: false
    t.text "resposta"
    t.jsonb "navegacoes", default: [], null: false
    t.jsonb "artigos", default: [], null: false
    t.jsonb "acao"
    t.string "acao_estado"
    t.string "acao_resultado"
    t.bigint "execution_id"
    t.jsonb "passos", default: [], null: false
    t.jsonb "diagnostico", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "created_at"], name: "index_autonomia_guide_turns_on_account_id_and_created_at"
    t.index ["conversation_id", "created_at"], name: "index_autonomia_guide_turns_on_conversation_id_and_created_at"
    t.index ["execution_id"], name: "index_autonomia_guide_turns_on_execution_id"
    t.index ["pedido_id"], name: "index_autonomia_guide_turns_on_pedido_id", unique: true
  end

  create_table "autonomia_guide_vigias", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "criado_por_id"
    t.string "nome", limit: 120, null: false
    t.string "origem", default: "pessoa", null: false
    t.jsonb "leitura", default: {}, null: false
    t.jsonb "gatilho", default: {}, null: false
    t.jsonb "para_quem", default: [], null: false
    t.string "gravidade", default: "info", null: false
    t.boolean "ativa", default: true, null: false
    t.datetime "silenciada_ate"
    t.jsonb "linha_de_base", default: {}, null: false
    t.string "ultima_janela"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "ativa"], name: "index_autonomia_guide_vigias_on_account_id_and_ativa"
    t.index ["criado_por_id"], name: "index_autonomia_guide_vigias_on_criado_por_id"
  end

  create_table "autonomia_guide_voice_sessions", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id", null: false
    t.bigint "conversation_id"
    t.string "sessao_id", null: false
    t.string "modelo", null: false
    t.string "origem_da_chave", null: false
    t.string "status", default: "aberta", null: false
    t.string "motivo"
    t.integer "segundos", default: 0, null: false
    t.decimal "custo", precision: 12, scale: 6, default: "0.0", null: false
    t.datetime "batimento_em", null: false
    t.datetime "encerrada_em"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_autonomia_guide_voice_sessions_on_account_id"
    t.index ["batimento_em"], name: "idx_autonomia_guide_voice_sessions_batimento", where: "((status)::text <> 'encerrada'::text)"
    t.index ["conversation_id"], name: "index_autonomia_guide_voice_sessions_on_conversation_id"
    t.index ["sessao_id"], name: "index_autonomia_guide_voice_sessions_on_sessao_id", unique: true
    t.index ["user_id"], name: "idx_autonomia_guide_voice_sessions_uma_aberta", unique: true, where: "((status)::text = 'aberta'::text)"
    t.index ["user_id"], name: "index_autonomia_guide_voice_sessions_on_user_id"
  end

  create_table "autonomia_insurance_connections", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "provider", default: "agger", null: false
    t.string "status", default: "not_configured", null: false
    t.text "username"
    t.text "password"
    t.string "username_hint"
    t.string "external_account_label"
    t.jsonb "capabilities", default: {}, null: false
    t.string "capabilities_version"
    t.string "last_error"
    t.datetime "last_authenticated_at"
    t.datetime "last_healthcheck_at"
    t.datetime "last_capability_scan_at"
    t.datetime "session_expires_at"
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "session_payload"
    t.index ["account_id", "provider"], name: "idx_autonomia_insurance_connections_account_provider", unique: true
  end

  create_table "autonomia_planos_de_agente", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "agente", null: false
    t.integer "preco_mensal_centavos", null: false
    t.string "moeda", null: false
    t.integer "dias_gratis", null: false
    t.datetime "gratis_desde"
    t.boolean "liberado", default: false, null: false
    t.datetime "liberado_em"
    t.string "origem", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "agente"], name: "idx_autonomia_planos_de_agente_conta_agente", unique: true
    t.index ["agente", "liberado"], name: "idx_autonomia_planos_de_agente_agente_liberado"
    t.check_constraint "dias_gratis >= 0", name: "chk_autonomia_planos_de_agente_dias"
    t.check_constraint "liberado = (liberado_em IS NOT NULL)", name: "chk_autonomia_planos_de_agente_liberado_em"
    t.check_constraint "preco_mensal_centavos >= 0", name: "chk_autonomia_planos_de_agente_preco"
  end

  create_table "autonomia_prontas_aeronaves", force: :cascade do |t|
    t.integer "geracao", null: false
    t.string "matricula", null: false
    t.jsonb "dados", default: {}, null: false
    t.index ["geracao", "matricula"], name: "idx_prontas_aeronaves_matricula"
  end

  create_table "autonomia_prontas_bases", force: :cascade do |t|
    t.string "base", null: false
    t.integer "geracao_ativa"
    t.datetime "atualizado_em"
    t.integer "linhas", default: 0, null: false
    t.datetime "tentado_em"
    t.datetime "falhou_em"
    t.string "motivo_da_falha"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["base"], name: "idx_prontas_bases_base", unique: true
  end

  create_table "autonomia_prontas_focos_queimada", force: :cascade do |t|
    t.integer "geracao", null: false
    t.datetime "detectado_em", null: false
    t.decimal "latitude", precision: 9, scale: 5, null: false
    t.decimal "longitude", precision: 9, scale: 5, null: false
    t.string "codigo_municipio"
    t.string "bioma"
    t.string "satelite"
    t.index ["geracao", "codigo_municipio", "detectado_em"], name: "idx_prontas_focos_municipio"
    t.index ["geracao", "latitude"], name: "idx_prontas_focos_latitude"
  end

  create_table "autonomia_prontas_geracao_distribuida", force: :cascade do |t|
    t.integer "geracao", null: false
    t.string "cep"
    t.string "codigo_municipio"
    t.string "uf"
    t.string "tipo", null: false
    t.string "classe"
    t.integer "quantidade", default: 0, null: false
    t.decimal "potencia_kw", precision: 14, scale: 2, default: "0.0", null: false
    t.index ["geracao", "cep"], name: "idx_prontas_gd_cep"
    t.index ["geracao", "codigo_municipio"], name: "idx_prontas_gd_municipio"
  end

  create_table "autonomia_prontas_operadoras_ans", force: :cascade do |t|
    t.integer "geracao", null: false
    t.string "registro_ans", null: false
    t.string "cnpj"
    t.string "razao_social"
    t.string "nome_fantasia"
    t.string "nome_busca"
    t.string "modalidade"
    t.string "cidade"
    t.string "uf"
    t.date "registrada_em"
    t.boolean "ativa", default: true, null: false
    t.date "cancelada_em"
    t.string "motivo_do_cancelamento"
    t.index ["geracao", "cnpj"], name: "idx_prontas_operadoras_cnpj"
    t.index ["geracao", "registro_ans"], name: "idx_prontas_operadoras_registro"
  end

  create_table "autonomia_prontas_proxies", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "proxy_address", null: false
    t.integer "proxy_port", null: false
    t.string "webshare_proxy_id"
    t.datetime "assigned_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_autonomia_prontas_proxies_on_account_id", unique: true
    t.index ["proxy_address"], name: "index_autonomia_prontas_proxies_on_proxy_address", unique: true
  end

  create_table "autonomia_prontas_proxy_quarantines", force: :cascade do |t|
    t.string "proxy_address", null: false
    t.datetime "quarantined_until", null: false
    t.string "reason", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["proxy_address"], name: "index_autonomia_prontas_proxy_quarantines_on_proxy_address", unique: true
  end

  create_table "autonomia_prontas_transportadores", force: :cascade do |t|
    t.integer "geracao", null: false
    t.string "rntrc", null: false
    t.string "cnpj"
    t.string "nome"
    t.string "nome_busca"
    t.string "categoria", null: false
    t.string "situacao", null: false
    t.string "municipio"
    t.string "uf"
    t.date "cadastrado_em"
    t.date "situacao_desde"
    t.boolean "equiparado"
    t.index ["geracao", "cnpj"], name: "idx_prontas_transportadores_cnpj", where: "(cnpj IS NOT NULL)"
    t.index ["geracao", "rntrc"], name: "idx_prontas_transportadores_rntrc"
    t.index ["nome_busca"], name: "idx_prontas_transportadores_nome", opclass: :gin_trgm_ops, where: "(nome_busca IS NOT NULL)", using: :gin
  end

  create_table "autonomia_prospecting_company_profiles", force: :cascade do |t|
    t.string "cnpj", limit: 14, null: false
    t.string "legal_name"
    t.string "trade_name"
    t.string "registration_status"
    t.string "registration_state"
    t.string "legal_nature_code"
    t.string "legal_nature_text"
    t.jsonb "data", default: {}, null: false
    t.jsonb "qsa", default: [], null: false
    t.jsonb "owners", default: [], null: false
    t.jsonb "sources", default: [], null: false
    t.datetime "verified_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["cnpj"], name: "index_autonomia_prospecting_company_profiles_on_cnpj", unique: true
  end

  create_table "autonomia_prospecting_leads", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "prospect_search_id"
    t.bigint "contact_id"
    t.bigint "crm_card_id"
    t.string "provider", default: "mock", null: false
    t.string "provider_place_id"
    t.string "name", null: false
    t.string "phone"
    t.string "website"
    t.string "address"
    t.string "city"
    t.string "state"
    t.string "country"
    t.decimal "latitude", precision: 10, scale: 6
    t.decimal "longitude", precision: 10, scale: 6
    t.decimal "rating", precision: 3, scale: 2
    t.integer "reviews_count"
    t.string "category"
    t.string "dedupe_key", null: false
    t.integer "status", default: 0, null: false
    t.jsonb "raw_payload", default: {}, null: false
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "discard_reason"
    t.decimal "score", precision: 5, scale: 2
    t.decimal "priority_score", precision: 5, scale: 2
    t.integer "priority_position"
    t.integer "search_rank"
    t.jsonb "score_breakdown", default: {}, null: false
    t.jsonb "negative_factors", default: [], null: false
    t.string "human_insight"
    t.string "enrichment_status", default: "pending", null: false
    t.datetime "enrichment_requested_at"
    t.datetime "enrichment_completed_at"
    t.string "enrichment_source"
    t.string "enrichment_error"
    t.jsonb "enriched_data", default: {}, null: false
    t.string "decision_name"
    t.string "decision_role"
    t.decimal "decision_confidence", precision: 3, scale: 2
    t.string "decision_source_url"
    t.string "decision_linkedin"
    t.string "decision_instagram"
    t.string "enriched_email"
    t.string "enriched_whatsapp"
    t.string "enriched_instagram"
    t.string "enriched_linkedin"
    t.string "enriched_facebook"
    t.string "enriched_cnpj"
    t.text "enrichment_summary"
    t.string "neighborhood"
    t.string "google_maps_uri"
    t.boolean "has_photos"
    t.integer "photo_count"
    t.boolean "open_now"
    t.boolean "has_opening_hours"
    t.integer "enrichment_failed_attempts", default: 0, null: false
    t.string "company_research_status", default: "not_researched", null: false
    t.string "decision_research_status", default: "not_researched", null: false
    t.datetime "research_requested_at"
    t.datetime "research_started_at"
    t.datetime "research_completed_at"
    t.boolean "research_reused", default: false, null: false
    t.string "research_error"
    t.bigint "company_profile_id"
    t.integer "research_attempts", default: 0, null: false
    t.datetime "consent_refused_at"
    t.bigint "consent_refused_by_id"
    t.index ["account_id", "dedupe_key"], name: "index_autonomia_prospecting_leads_on_account_id_and_dedupe_key", unique: true
    t.index ["account_id", "enrichment_completed_at"], name: "idx_autonomia_prospecting_leads_account_enriched_at"
    t.index ["account_id", "enrichment_status"], name: "idx_autonomia_prospecting_leads_account_enrichment"
    t.index ["account_id", "priority_score"], name: "idx_autonomia_prospecting_leads_account_priority"
    t.index ["account_id", "provider", "provider_place_id"], name: "idx_autonomia_prospecting_leads_provider_place", unique: true, where: "(provider_place_id IS NOT NULL)"
    t.index ["account_id", "score"], name: "idx_autonomia_prospecting_leads_account_score"
    t.index ["account_id", "search_rank"], name: "idx_autonomia_prospecting_leads_account_search_rank"
    t.index ["account_id", "status"], name: "index_autonomia_prospecting_leads_on_account_id_and_status"
    t.index ["account_id"], name: "idx_autonomia_prospecting_leads_consent_refused", where: "(consent_refused_at IS NOT NULL)"
    t.index ["account_id"], name: "index_autonomia_prospecting_leads_on_account_id"
    t.index ["company_profile_id"], name: "idx_autonomia_prospecting_leads_company_profile"
    t.index ["company_research_status"], name: "idx_autonomia_prospecting_leads_research_status", where: "((company_research_status)::text = ANY (ARRAY[('queued'::character varying)::text, ('researching'::character varying)::text, ('waiting_capacity'::character varying)::text]))"
    t.index ["contact_id"], name: "index_autonomia_prospecting_leads_on_contact_id"
    t.index ["crm_card_id"], name: "index_autonomia_prospecting_leads_on_crm_card_id"
    t.index ["prospect_search_id"], name: "index_autonomia_prospecting_leads_on_search_id"
    t.index ["provider", "provider_place_id"], name: "idx_autonomia_prospecting_leads_researched_place", where: "(company_profile_id IS NOT NULL)"
  end

  create_table "autonomia_prospecting_list_leads", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "prospect_list_id", null: false
    t.bigint "prospect_lead_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_autonomia_prospecting_list_leads_on_account_id"
    t.index ["prospect_lead_id"], name: "idx_autonomia_prospecting_list_leads_lead_id"
    t.index ["prospect_list_id", "prospect_lead_id"], name: "idx_autonomia_prospecting_list_leads_unique", unique: true
    t.index ["prospect_list_id"], name: "idx_autonomia_prospecting_list_leads_list_id"
  end

  create_table "autonomia_prospecting_lists", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id"
    t.string "name", null: false
    t.text "description"
    t.integer "status", default: 0, null: false
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "name"], name: "index_autonomia_prospecting_lists_on_account_id_and_name"
    t.index ["account_id"], name: "index_autonomia_prospecting_lists_on_account_id"
    t.index ["user_id"], name: "index_autonomia_prospecting_lists_on_user_id"
  end

  create_table "autonomia_prospecting_saved_presets", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id"
    t.string "name", null: false
    t.string "score_mode", null: false
    t.jsonb "filters", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "account_id, lower((name)::text)", name: "idx_autonomia_prospecting_saved_presets_account_name", unique: true
    t.index ["user_id"], name: "idx_autonomia_prospecting_saved_presets_user"
  end

  create_table "autonomia_prospecting_scoring_profile_accounts", force: :cascade do |t|
    t.bigint "scoring_profile_id", null: false
    t.bigint "account_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "idx_autonomia_prospecting_scoring_profile_accounts_account"
    t.index ["scoring_profile_id", "account_id"], name: "idx_autonomia_prospecting_scoring_profile_accounts_unique", unique: true
  end

  create_table "autonomia_prospecting_scoring_profiles", force: :cascade do |t|
    t.string "name", default: "Padrão", null: false
    t.jsonb "weights", default: {}, null: false
    t.boolean "default", default: false, null: false
    t.bigint "created_by_id"
    t.bigint "updated_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_by_id"], name: "index_autonomia_prospecting_scoring_profiles_on_created_by_id"
    t.index ["default"], name: "idx_autonomia_prospecting_scoring_profiles_default", unique: true, where: "(\"default\" = true)"
    t.index ["updated_by_id"], name: "index_autonomia_prospecting_scoring_profiles_on_updated_by_id"
  end

  create_table "autonomia_prospecting_searches", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id"
    t.string "query", null: false
    t.string "location"
    t.integer "radius"
    t.string "provider", default: "mock", null: false
    t.integer "status", default: 0, null: false
    t.integer "requested_limit", default: 20, null: false
    t.integer "consumed_api_units", default: 0, null: false
    t.string "cache_fingerprint"
    t.datetime "cache_expires_at"
    t.string "area_type", default: "radius", null: false
    t.jsonb "area_config", default: {}, null: false
    t.jsonb "categories", default: [], null: false
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "area_type"], name: "idx_autonomia_prospecting_searches_acc_area"
    t.index ["account_id", "cache_fingerprint"], name: "idx_autonomia_prospecting_searches_acc_cache_fp"
    t.index ["account_id", "created_at"], name: "idx_autonomia_prospecting_searches_acc_created"
    t.index ["account_id"], name: "index_autonomia_prospecting_searches_on_account_id"
    t.index ["user_id"], name: "index_autonomia_prospecting_searches_on_user_id"
  end

  create_table "autonomia_prospecting_settings", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.boolean "provider_enabled", default: false, null: false
    t.string "provider", default: "google_places", null: false
    t.integer "default_limit", default: 20, null: false
    t.integer "max_results_per_search", default: 20, null: false
    t.integer "daily_limit"
    t.integer "monthly_limit"
    t.integer "cache_ttl_seconds", default: 86400, null: false
    t.boolean "enrichment_enabled", default: false, null: false
    t.string "google_places_api_key"
    t.string "google_maps_browser_api_key"
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "default_crm_pipeline_id"
    t.bigint "default_crm_stage_id"
    t.string "scoring_mode", default: "profile", null: false
    t.bigint "scoring_profile_id"
    t.jsonb "custom_scoring_weights", default: {}, null: false
    t.index ["account_id"], name: "index_autonomia_prospecting_settings_on_account_id", unique: true
    t.index ["default_crm_pipeline_id"], name: "idx_autonomia_prospecting_settings_default_pipeline"
    t.index ["default_crm_stage_id"], name: "idx_autonomia_prospecting_settings_default_stage"
    t.index ["scoring_profile_id"], name: "idx_autonomia_prospecting_settings_scoring_profile"
  end

  create_table "autonomia_user_links", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "identity_user_id", null: false
    t.string "email", null: false
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["email"], name: "index_autonomia_user_links_on_email"
    t.index ["identity_user_id"], name: "index_autonomia_user_links_on_identity_user_id", unique: true
    t.index ["user_id"], name: "index_autonomia_user_links_on_user_id"
  end

  create_table "brand_import_jobs", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id"
    t.string "url", null: false
    t.integer "status", default: 0, null: false
    t.jsonb "result"
    t.string "error_code"
    t.datetime "started_at"
    t.datetime "finished_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "created_at"], name: "index_brand_import_jobs_on_account_id_and_created_at"
    t.index ["account_id"], name: "idx_brand_import_jobs_one_active_per_account", unique: true, where: "(status = ANY (ARRAY[0, 1]))"
    t.index ["account_id"], name: "index_brand_import_jobs_on_account_id"
    t.index ["user_id"], name: "index_brand_import_jobs_on_user_id"
  end

  create_table "brand_kits", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "name", null: false
    t.boolean "is_default", default: false, null: false
    t.datetime "archived_at"
    t.jsonb "appearance", default: {}, null: false
    t.string "source_url"
    t.bigint "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "account_id, lower((name)::text)", name: "idx_brand_kits_live_name_per_account", unique: true, where: "(archived_at IS NULL)"
    t.index ["account_id"], name: "idx_brand_kits_one_default_per_account", unique: true, where: "(is_default AND (archived_at IS NULL))"
    t.index ["account_id"], name: "index_brand_kits_on_account_id"
    t.index ["created_by_id"], name: "index_brand_kits_on_created_by_id"
  end

  create_table "calls", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "inbox_id", null: false
    t.bigint "conversation_id", null: false
    t.bigint "contact_id", null: false
    t.bigint "message_id"
    t.bigint "accepted_by_agent_id"
    t.string "provider_call_id", null: false
    t.integer "provider", default: 0, null: false
    t.integer "direction", null: false
    t.string "status", default: "ringing", null: false
    t.datetime "started_at"
    t.integer "duration_seconds"
    t.string "end_reason"
    t.jsonb "meta", default: {}
    t.text "transcript"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "ring_state", default: {}, null: false
    t.index ["account_id", "contact_id"], name: "index_calls_on_account_id_and_contact_id"
    t.index ["account_id", "conversation_id"], name: "index_calls_on_account_id_and_conversation_id"
    t.index ["account_id", "created_at"], name: "index_calls_on_account_id_and_created_at"
    t.index ["message_id"], name: "index_calls_on_message_id"
    t.index ["provider", "created_at"], name: "index_calls_ringing_on_provider_and_created_at", where: "((status)::text = 'ringing'::text)"
    t.index ["provider", "provider_call_id"], name: "index_calls_on_provider_and_provider_call_id", unique: true
  end

  create_table "campaign_audience_links", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "campaign_type", null: false
    t.bigint "campaign_id", null: false
    t.bigint "campaign_import_id"
    t.jsonb "variable_bindings", default: {}, null: false
    t.jsonb "variable_defaults", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "janela_de_compra_dias", default: 7, null: false
    t.integer "grupo_de_controle_pct", default: 0, null: false
    t.string "teste_criterio"
    t.integer "teste_divisao", default: 50, null: false
    t.integer "teste_espera_horas", default: 4, null: false
    t.string "teste_estado"
    t.integer "teste_resto", default: 0, null: false
    t.datetime "teste_escolhe_em"
    t.integer "teste_vencedora"
    t.string "teste_escolhida_por"
    t.bigint "teste_escolhida_por_user_id"
    t.datetime "teste_escolhida_em"
    t.jsonb "segunda_versao", default: {}, null: false
    t.index ["account_id"], name: "index_campaign_audience_links_on_account_id"
    t.index ["campaign_import_id"], name: "index_campaign_audience_links_on_campaign_import_id"
    t.index ["campaign_type", "campaign_id"], name: "index_campaign_audience_links_on_campaign_type_and_campaign_id", unique: true
  end

  create_table "campaign_control_contacts", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "campaign_audience_link_id", null: false
    t.bigint "contact_id", null: false
    t.datetime "created_at", null: false
    t.index ["account_id"], name: "index_campaign_control_contacts_on_account_id"
    t.index ["campaign_audience_link_id", "contact_id"], name: "idx_campaign_control_contacts_link_contact", unique: true
    t.index ["contact_id"], name: "index_campaign_control_contacts_on_contact_id"
  end

  create_table "campaign_free_text_deliveries", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "campaign_id", null: false
    t.bigint "campaign_recipient_id", null: false
    t.bigint "inbox_id", null: false
    t.string "source_id", null: false
    t.bigint "message_id"
    t.datetime "fell_back_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["campaign_id"], name: "index_campaign_free_text_deliveries_on_campaign_id"
    t.index ["campaign_recipient_id"], name: "idx_campaign_free_text_deliveries_recipient", unique: true
    t.index ["inbox_id", "source_id"], name: "idx_campaign_free_text_deliveries_source", unique: true
    t.index ["message_id"], name: "index_campaign_free_text_deliveries_on_message_id"
  end

  create_table "campaign_free_texts", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "campaign_id", null: false
    t.text "content", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_campaign_free_texts_on_account_id"
    t.index ["campaign_id"], name: "index_campaign_free_texts_on_campaign_id", unique: true
  end

  create_table "campaign_import_labels", force: :cascade do |t|
    t.bigint "campaign_import_id", null: false
    t.bigint "label_id"
    t.string "title", null: false
    t.integer "kind", default: 0, null: false
    t.integer "batch_index"
    t.integer "planned_count", default: 0, null: false
    t.integer "applied_count", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["campaign_import_id", "title"], name: "idx_campaign_import_labels_on_import_and_title", unique: true
    t.index ["campaign_import_id"], name: "index_campaign_import_labels_on_campaign_import_id"
    t.index ["label_id"], name: "index_campaign_import_labels_on_label_id"
  end

  create_table "campaign_import_rows", force: :cascade do |t|
    t.bigint "campaign_import_id", null: false
    t.integer "row_number", null: false
    t.string "raw_name"
    t.string "raw_phone_masked"
    t.string "normalized_name"
    t.string "normalized_phone_hash"
    t.bigint "contact_id"
    t.boolean "was_existing_contact", default: false, null: false
    t.jsonb "labels_applied", default: [], null: false
    t.integer "batch_index"
    t.integer "status", default: 0, null: false
    t.jsonb "error_messages", default: [], null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "email_masked"
    t.string "normalized_email_hash"
    t.string "company_name"
    t.jsonb "extra_values", default: {}, null: false
    t.bigint "company_id"
    t.string "company_result"
    t.index ["campaign_import_id", "row_number"], name: "idx_campaign_import_rows_on_import_and_row_number", unique: true
    t.index ["campaign_import_id", "status"], name: "index_campaign_import_rows_on_campaign_import_id_and_status"
    t.index ["campaign_import_id"], name: "index_campaign_import_rows_on_campaign_import_id"
    t.index ["company_id"], name: "index_campaign_import_rows_on_company_id"
    t.index ["contact_id"], name: "index_campaign_import_rows_on_contact_id"
    t.index ["normalized_email_hash"], name: "index_campaign_import_rows_on_normalized_email_hash"
    t.index ["normalized_phone_hash"], name: "index_campaign_import_rows_on_normalized_phone_hash"
  end

  create_table "campaign_imports", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id", null: false
    t.bigint "data_import_id"
    t.integer "status", default: 0, null: false
    t.integer "undo_status", default: 0, null: false
    t.string "source_filename"
    t.string "source_content_type"
    t.string "source_format"
    t.bigint "source_byte_size"
    t.integer "total_rows", default: 0, null: false
    t.integer "valid_rows", default: 0, null: false
    t.integer "invalid_rows", default: 0, null: false
    t.integer "duplicate_file_rows", default: 0, null: false
    t.integer "imported_contacts_count", default: 0, null: false
    t.integer "existing_contacts_count", default: 0, null: false
    t.integer "failed_contacts_count", default: 0, null: false
    t.integer "new_contacts_estimate", default: 0, null: false
    t.integer "processed_records", default: 0, null: false
    t.integer "failed_records", default: 0, null: false
    t.integer "new_contacts_count", default: 0, null: false
    t.integer "existing_contacts_updated_count", default: 0, null: false
    t.string "mode"
    t.string "campaign_name"
    t.string "campaign_slug"
    t.string "base_label"
    t.integer "batch_count", default: 0, null: false
    t.jsonb "labels_payload", default: {}, null: false
    t.jsonb "validation_summary", default: {}, null: false
    t.jsonb "options", default: {}, null: false
    t.datetime "started_at"
    t.datetime "validated_at"
    t.datetime "confirmed_at"
    t.datetime "queued_at"
    t.datetime "import_started_at"
    t.datetime "import_finished_at"
    t.datetime "completed_at"
    t.datetime "failed_at"
    t.datetime "undo_started_at"
    t.datetime "undo_finished_at"
    t.datetime "undo_completed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "name"
    t.jsonb "channels", default: {}, null: false
    t.jsonb "extra_columns", default: [], null: false
    t.jsonb "schema_resolution", default: {}, null: false
    t.integer "companies_created_count", default: 0, null: false
    t.integer "companies_reused_count", default: 0, null: false
    t.integer "companies_kept_count", default: 0, null: false
    t.integer "company_contacts_linked_count", default: 0, null: false
    t.index ["account_id", "campaign_slug"], name: "index_campaign_imports_on_account_id_and_campaign_slug"
    t.index ["account_id", "created_at"], name: "index_campaign_imports_on_account_id_and_created_at"
    t.index ["account_id", "status"], name: "index_campaign_imports_on_account_id_and_status"
    t.index ["account_id"], name: "index_campaign_imports_on_account_id"
    t.index ["data_import_id"], name: "index_campaign_imports_on_data_import_id"
    t.index ["user_id"], name: "index_campaign_imports_on_user_id"
  end

  create_table "campaign_journey_drafts", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id"
    t.bigint "email_campaign_id"
    t.string "title", default: "", null: false
    t.string "channel", default: "", null: false
    t.jsonb "payload", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "updated_at"], name: "index_campaign_journey_drafts_on_account_id_and_updated_at"
    t.index ["email_campaign_id"], name: "index_campaign_journey_drafts_on_email_campaign_id"
    t.index ["user_id"], name: "index_campaign_journey_drafts_on_user_id"
  end

  create_table "campaign_pauses", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "pausable_type", null: false
    t.bigint "pausable_id", null: false
    t.string "source", null: false
    t.string "reason_code", null: false
    t.jsonb "details", default: {}, null: false
    t.bigint "paused_by_id"
    t.datetime "paused_at", null: false
    t.bigint "resumed_by_id"
    t.datetime "resumed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_campaign_pauses_on_account_id"
    t.index ["pausable_type", "pausable_id", "paused_at"], name: "idx_campaign_pauses_on_pausable"
    t.index ["pausable_type", "pausable_id"], name: "idx_campaign_pauses_one_open", unique: true, where: "(resumed_at IS NULL)"
  end

  create_table "campaign_recipients", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "campaign_id", null: false
    t.bigint "contact_id", null: false
    t.bigint "inbox_id", null: false
    t.string "source_id"
    t.integer "status", default: 0, null: false
    t.string "error_code"
    t.string "error_title"
    t.text "error_message"
    t.text "message_content"
    t.datetime "sent_at"
    t.datetime "delivered_at"
    t.datetime "read_at"
    t.datetime "failed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "adiado_ate"
    t.bigint "contact_inbox_id"
    t.datetime "send_attempted_at"
    t.index ["account_id", "campaign_id"], name: "index_campaign_recipients_on_account_id_and_campaign_id"
    t.index ["account_id"], name: "index_campaign_recipients_on_account_id"
    t.index ["adiado_ate"], name: "idx_campaign_recipients_adiado_ate", where: "(adiado_ate IS NOT NULL)"
    t.index ["campaign_id", "contact_id"], name: "index_campaign_recipients_on_campaign_id_and_contact_id", unique: true
    t.index ["campaign_id", "status"], name: "index_campaign_recipients_on_campaign_id_and_status"
    t.index ["campaign_id"], name: "index_campaign_recipients_on_campaign_id"
    t.index ["contact_id"], name: "index_campaign_recipients_on_contact_id"
    t.index ["contact_inbox_id"], name: "index_campaign_recipients_on_contact_inbox_id"
    t.index ["inbox_id"], name: "index_campaign_recipients_on_inbox_id"
    t.index ["source_id"], name: "index_campaign_recipients_on_source_id", unique: true, where: "(source_id IS NOT NULL)"
  end

  create_table "campaign_reply_codes", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "campaign_type", null: false
    t.bigint "campaign_id", null: false
    t.string "code", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_campaign_reply_codes_on_account_id"
    t.index ["campaign_type", "campaign_id"], name: "index_campaign_reply_codes_on_campaign_type_and_campaign_id", unique: true
    t.index ["code"], name: "index_campaign_reply_codes_on_code", unique: true
  end

  create_table "campaign_version_contacts", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "campaign_audience_link_id", null: false
    t.bigint "contact_id", null: false
    t.integer "versao", null: false
    t.string "fase", null: false
    t.datetime "created_at", null: false
    t.index ["account_id"], name: "index_campaign_version_contacts_on_account_id"
    t.index ["campaign_audience_link_id", "contact_id"], name: "idx_campaign_version_contacts_link_contact", unique: true
    t.index ["campaign_audience_link_id", "versao", "fase"], name: "idx_campaign_version_contacts_link_versao"
    t.index ["contact_id"], name: "index_campaign_version_contacts_on_contact_id"
  end

  create_table "campaigns", force: :cascade do |t|
    t.integer "display_id", null: false
    t.string "title", null: false
    t.text "description"
    t.text "message", null: false
    t.integer "sender_id"
    t.boolean "enabled", default: true
    t.bigint "account_id", null: false
    t.bigint "inbox_id", null: false
    t.jsonb "trigger_rules", default: {}
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "campaign_type", default: 0, null: false
    t.integer "campaign_status", default: 0, null: false
    t.jsonb "audience", default: []
    t.datetime "scheduled_at", precision: nil
    t.boolean "trigger_only_during_business_hours", default: false
    t.jsonb "template_params"
    t.datetime "started_at"
    t.datetime "completed_at"
    t.bigint "whatsapp_cursor"
    t.index ["account_id"], name: "index_campaigns_on_account_id"
    t.index ["campaign_status"], name: "index_campaigns_on_campaign_status"
    t.index ["campaign_type"], name: "index_campaigns_on_campaign_type"
    t.index ["inbox_id"], name: "index_campaigns_on_inbox_id"
    t.index ["scheduled_at"], name: "index_campaigns_on_scheduled_at"
  end

  create_table "campanha_opcoes_de_envio", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "campanha_type", null: false
    t.bigint "campanha_id", null: false
    t.boolean "melhor_horario", default: false, null: false
    t.string "reenvio_quem"
    t.integer "reenvio_dias"
    t.jsonb "reenvio_mensagem"
    t.string "reenvio_status"
    t.datetime "reenvio_em"
    t.string "reenvio_campanha_type"
    t.bigint "reenvio_campanha_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "idx_campanha_opcoes_de_envio_conta"
    t.index ["campanha_type", "campanha_id"], name: "idx_campanha_opcoes_de_envio_campanha", unique: true
    t.index ["reenvio_status", "reenvio_em"], name: "idx_campanha_opcoes_de_envio_reenvio"
  end

  create_table "canned_responses", id: :serial, force: :cascade do |t|
    t.integer "account_id", null: false
    t.string "short_code"
    t.text "content"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
  end

  create_table "captain_assistant_responses", force: :cascade do |t|
    t.string "question", null: false
    t.text "answer", null: false
    t.vector "embedding", limit: 1536
    t.bigint "assistant_id", null: false
    t.bigint "documentable_id"
    t.bigint "account_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "status", default: 1, null: false
    t.string "documentable_type"
    t.boolean "edited", default: false, null: false
    t.index ["account_id"], name: "index_captain_assistant_responses_on_account_id"
    t.index ["assistant_id"], name: "index_captain_assistant_responses_on_assistant_id"
    t.index ["documentable_id", "documentable_type"], name: "idx_cap_asst_resp_on_documentable"
    t.index ["status"], name: "index_captain_assistant_responses_on_status"
  end

  create_table "captain_assistants", force: :cascade do |t|
    t.string "name", null: false
    t.bigint "account_id", null: false
    t.text "description"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "config", default: {}, null: false
    t.jsonb "response_guidelines", default: []
    t.jsonb "guardrails", default: []
    t.index ["account_id"], name: "index_captain_assistants_on_account_id"
  end

  create_table "captain_custom_tools", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "slug", null: false
    t.string "title", null: false
    t.text "description"
    t.string "http_method", default: "GET", null: false
    t.text "endpoint_url", null: false
    t.text "request_template"
    t.text "response_template"
    t.string "auth_type", default: "none"
    t.jsonb "auth_config", default: {}
    t.jsonb "param_schema", default: []
    t.boolean "enabled", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "assistant_id"
    t.jsonb "headers", default: {}, null: false
    t.jsonb "source_metadata"
    t.jsonb "settings", default: {}, null: false
    t.index ["account_id"], name: "index_captain_custom_tools_on_account_id"
    t.index ["assistant_id", "slug"], name: "index_captain_custom_tools_on_assistant_id_and_slug", unique: true
  end

  create_table "captain_documents", force: :cascade do |t|
    t.string "name"
    t.text "external_link", null: false
    t.text "content"
    t.bigint "assistant_id", null: false
    t.bigint "account_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "status", default: 0, null: false
    t.jsonb "metadata", default: {}
    t.integer "sync_status"
    t.datetime "last_synced_at"
    t.datetime "last_sync_attempted_at"
    t.index "assistant_id, md5(external_link)", name: "idx_captain_documents_on_assistant_id_and_external_link_md5", unique: true
    t.index ["account_id", "assistant_id", "sync_status", "last_synced_at"], name: "idx_captain_documents_on_account_assistant_sync_stats"
    t.index ["account_id", "sync_status"], name: "index_captain_documents_on_account_id_and_sync_status"
    t.index ["account_id"], name: "index_captain_documents_on_account_id"
    t.index ["assistant_id"], name: "index_captain_documents_on_assistant_id"
    t.index ["status"], name: "index_captain_documents_on_status"
  end

  create_table "captain_faq_observations", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "conversation_id", null: false
    t.bigint "faq_suggestion_id"
    t.string "generated_question", null: false
    t.text "generated_answer", null: false
    t.string "language", default: "en", null: false
    t.integer "status", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_captain_faq_observations_on_account_id"
    t.index ["conversation_id", "faq_suggestion_id"], name: "idx_captain_faq_observations_on_conversation_and_suggestion", unique: true, where: "(faq_suggestion_id IS NOT NULL)"
    t.index ["conversation_id"], name: "index_captain_faq_observations_on_conversation_id"
    t.index ["faq_suggestion_id"], name: "index_captain_faq_observations_on_faq_suggestion_id"
  end

  create_table "captain_faq_suggestions", force: :cascade do |t|
    t.string "question", null: false
    t.text "answer", null: false
    t.vector "embedding", limit: 1536
    t.bigint "assistant_id", null: false
    t.bigint "account_id", null: false
    t.string "language", default: "en", null: false
    t.integer "source_count", default: 0, null: false
    t.integer "status", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "assistant_id", "status", "language"], name: "idx_cap_faq_suggestions_on_account_assistant_status_language"
    t.index ["account_id"], name: "index_captain_faq_suggestions_on_account_id"
    t.index ["assistant_id"], name: "index_captain_faq_suggestions_on_assistant_id"
    t.index ["embedding"], name: "vector_idx_captain_faq_suggestions_embedding", opclass: :vector_cosine_ops, using: :ivfflat
  end

  create_table "captain_inboxes", force: :cascade do |t|
    t.bigint "captain_assistant_id", null: false
    t.bigint "inbox_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["captain_assistant_id", "inbox_id"], name: "index_captain_inboxes_on_captain_assistant_id_and_inbox_id", unique: true
    t.index ["captain_assistant_id"], name: "index_captain_inboxes_on_captain_assistant_id"
    t.index ["inbox_id"], name: "index_captain_inboxes_on_inbox_id"
  end

  create_table "captain_mcp_servers", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "assistant_id", null: false
    t.text "url", null: false
    t.string "name", null: false
    t.string "auth_type", default: "none", null: false
    t.string "auth_header"
    t.jsonb "auth_config", default: {}
    t.jsonb "oauth_credentials", default: {}
    t.string "status", default: "active", null: false
    t.text "last_error"
    t.boolean "enabled", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_captain_mcp_servers_on_account_id"
    t.index ["assistant_id", "url"], name: "index_captain_mcp_servers_on_assistant_id_and_url", unique: true
  end

  create_table "captain_mcp_tools", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "mcp_server_id", null: false
    t.string "name", null: false
    t.string "captain_name", null: false
    t.jsonb "approved_definition", default: {}, null: false
    t.string "approved_digest", null: false
    t.jsonb "param_sources", default: {}, null: false
    t.jsonb "settings", default: {}, null: false
    t.boolean "enabled", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "review_state", default: "current", null: false
    t.index ["account_id"], name: "index_captain_mcp_tools_on_account_id"
    t.index ["captain_name"], name: "index_captain_mcp_tools_on_captain_name", unique: true
    t.index ["mcp_server_id", "name"], name: "index_captain_mcp_tools_on_mcp_server_id_and_name", unique: true
  end

  create_table "captain_message_reports", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "conversation_id", null: false
    t.bigint "message_id", null: false
    t.bigint "user_id", null: false
    t.string "report_reason", null: false
    t.text "description"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_captain_message_reports_on_account_id"
    t.index ["conversation_id"], name: "index_captain_message_reports_on_conversation_id"
    t.index ["message_id"], name: "index_captain_message_reports_on_message_id"
    t.index ["user_id"], name: "index_captain_message_reports_on_user_id"
  end

  create_table "captain_scenarios", force: :cascade do |t|
    t.string "title"
    t.text "description"
    t.text "instruction"
    t.jsonb "tools", default: []
    t.boolean "enabled", default: true, null: false
    t.bigint "assistant_id", null: false
    t.bigint "account_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_captain_scenarios_on_account_id"
    t.index ["assistant_id", "enabled"], name: "index_captain_scenarios_on_assistant_id_and_enabled"
    t.index ["assistant_id"], name: "index_captain_scenarios_on_assistant_id"
    t.index ["enabled"], name: "index_captain_scenarios_on_enabled"
  end

  create_table "carteira_apolice_eventos", force: :cascade do |t|
    t.bigint "apolice_id", null: false
    t.string "tipo", null: false
    t.datetime "quando", null: false
    t.bigint "user_id"
    t.jsonb "valores", default: {}, null: false
    t.jsonb "mudancas"
    t.bigint "campaign_import_id"
    t.datetime "created_at", null: false
    t.index ["apolice_id", "quando"], name: "index_carteira_apolice_eventos_on_apolice_id_and_quando", order: { quando: :desc }
    t.index ["campaign_import_id"], name: "index_carteira_apolice_eventos_on_campaign_import_id", where: "(campaign_import_id IS NOT NULL)"
    t.index ["user_id"], name: "index_carteira_apolice_eventos_on_user_id", where: "(user_id IS NOT NULL)"
  end

  create_table "carteira_apolices", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "contact_id", null: false
    t.bigint "company_id"
    t.string "tipo", null: false
    t.string "ramo_original"
    t.string "seguradora", null: false
    t.string "seguradora_chave", null: false
    t.string "numero"
    t.string "numero_chave"
    t.date "inicio_vigencia"
    t.date "fim_vigencia", null: false
    t.bigint "valor_centavos"
    t.string "bem"
    t.datetime "cancelado_em"
    t.string "origem", null: false
    t.bigint "campaign_import_id"
    t.jsonb "corrigido_a_mao", default: [], null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "crm_card_id"
    t.datetime "renovacao_card_removido_em"
    t.bigint "apolice_anterior_id"
    t.datetime "renovado_em"
    t.datetime "nao_renovou_em"
    t.string "motivo_nao_renovou"
    t.string "motivo_escrito"
    t.bigint "leitura_id"
    t.jsonb "duvidas", default: [], null: false
    t.boolean "de_fora", default: false, null: false
    t.string "corretora_de_fora"
    t.datetime "lembrete_aceito_em"
    t.text "palavras_texto"
    t.datetime "palavras_enviadas_em"
    t.string "origem_ref"
    t.date "parcela_aberta_em"
    t.text "segurado_nascimento"
    t.string "segurado_sexo"
    t.string "cep"
    t.string "placa"
    t.integer "bonus_classe", limit: 2
    t.string "dono_documento"
    t.jsonb "coberturas"
    t.bigint "coberturas_do_pdf"
    t.datetime "coberturas_pedidas_em"
    t.integer "coberturas_falhas"
    t.index ["account_id", "fim_vigencia"], name: "index_carteira_apolices_on_account_id_and_fim_vigencia"
    t.index ["account_id", "origem", "origem_ref"], name: "idx_carteira_apolices_origem_ref", unique: true, where: "(origem_ref IS NOT NULL)"
    t.index ["account_id", "seguradora_chave", "numero_chave", "fim_vigencia"], name: "idx_carteira_apolices_seguradora_numero_vigencia", unique: true, where: "(numero_chave IS NOT NULL)"
    t.index ["apolice_anterior_id"], name: "idx_carteira_apolices_apolice_anterior", where: "(apolice_anterior_id IS NOT NULL)"
    t.index ["campaign_import_id"], name: "index_carteira_apolices_on_campaign_import_id", where: "(campaign_import_id IS NOT NULL)"
    t.index ["company_id"], name: "index_carteira_apolices_on_company_id", where: "(company_id IS NOT NULL)"
    t.index ["contact_id"], name: "index_carteira_apolices_on_contact_id"
    t.index ["crm_card_id"], name: "idx_carteira_apolices_crm_card", unique: true, where: "(crm_card_id IS NOT NULL)"
    t.index ["leitura_id"], name: "idx_carteira_apolices_leitura", where: "(leitura_id IS NOT NULL)"
    t.check_constraint "(numero IS NULL) = (numero_chave IS NULL)", name: "carteira_apolices_numero"
    t.check_constraint "apolice_anterior_id <> id", name: "carteira_apolices_anterior_nao_e_ela"
    t.check_constraint "bonus_classe >= 0 AND bonus_classe <= 10", name: "carteira_apolices_bonus"
    t.check_constraint "inicio_vigencia IS NULL OR fim_vigencia >= inicio_vigencia", name: "carteira_apolices_vigencia"
    t.check_constraint "length(cep::text) = 8 AND translate(cep::text, '0123456789'::text, ''::text) = ''::text", name: "carteira_apolices_cep"
    t.check_constraint "numero_chave::text <> ''::text AND seguradora_chave::text <> ''::text", name: "carteira_apolices_chaves"
    t.check_constraint "origem::text = ANY ('{planilha,manual,pdf,conector}'::text[])", name: "carteira_apolices_origem"
    t.check_constraint "segurado_sexo::text = ANY ('{F,M}'::text[])", name: "carteira_apolices_sexo"
    t.check_constraint "tipo::text = ANY ('{auto,residencial,vida,empresarial,outro}'::text[])", name: "carteira_apolices_tipo"
    t.check_constraint "valor_centavos IS NULL OR valor_centavos >= 0", name: "carteira_apolices_valor"
  end

  create_table "carteira_confirmacoes", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "contact_inbox_id", null: false
    t.string "documento"
    t.datetime "confirmada_em"
    t.datetime "usada_em"
    t.integer "erros", default: 0, null: false
    t.datetime "errou_em"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "numero"
    t.datetime "consultada_em"
    t.datetime "outra_pessoa_em"
    t.index ["account_id"], name: "index_carteira_confirmacoes_on_account_id"
    t.index ["contact_inbox_id"], name: "index_carteira_confirmacoes_on_contact_inbox_id", unique: true
  end

  create_table "carteira_leitura_itens", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "leitura_id", null: false
    t.integer "posicao", null: false
    t.string "estado", default: "lendo", null: false
    t.jsonb "campos", default: {}, null: false
    t.jsonb "duvidas", default: [], null: false
    t.bigint "contact_id"
    t.bigint "apolice_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_carteira_leitura_itens_on_account_id"
    t.index ["apolice_id"], name: "index_carteira_leitura_itens_on_apolice_id", where: "(apolice_id IS NOT NULL)"
    t.index ["contact_id"], name: "index_carteira_leitura_itens_on_contact_id", where: "(contact_id IS NOT NULL)"
    t.index ["leitura_id", "posicao"], name: "index_carteira_leitura_itens_on_leitura_id_and_posicao", unique: true
  end

  create_table "carteira_leituras", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id"
    t.string "origem", null: false
    t.string "estado", default: "lendo", null: false
    t.jsonb "totais", default: {}, null: false
    t.datetime "confirmada_em"
    t.datetime "desfeita_em"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "created_at"], name: "index_carteira_leituras_on_account_id_and_created_at"
    t.index ["user_id"], name: "index_carteira_leituras_on_user_id", where: "(user_id IS NOT NULL)"
    t.check_constraint "origem::text = ANY ('{pdf,conector}'::text[])", name: "carteira_leituras_origem"
  end

  create_table "carteira_links_dos_seguros", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "contact_id", null: false
    t.bigint "inbox_id"
    t.bigint "user_id"
    t.string "publico", null: false
    t.string "segredo_digest", null: false
    t.datetime "expira_em", null: false
    t.datetime "cancelado_em"
    t.datetime "enviado_em"
    t.datetime "aberto_em"
    t.integer "erros", default: 0, null: false
    t.integer "erros_no_total", default: 0, null: false
    t.datetime "errou_em"
    t.string "codigo_digest"
    t.datetime "codigo_expira_em"
    t.bigint "codigo_mensagem_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_carteira_links_dos_seguros_on_account_id"
    t.index ["codigo_digest"], name: "index_carteira_links_dos_seguros_on_codigo_digest", unique: true
    t.index ["contact_id"], name: "index_carteira_links_dos_seguros_on_contact_id"
    t.index ["inbox_id"], name: "index_carteira_links_dos_seguros_on_inbox_id"
    t.index ["publico"], name: "index_carteira_links_dos_seguros_on_publico", unique: true
    t.index ["user_id"], name: "index_carteira_links_dos_seguros_on_user_id"
  end

  create_table "carteira_renovacao_configs", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "pipeline_id"
    t.bigint "stage_id"
    t.integer "dias_antes", default: 60, null: false
    t.string "mensagens", default: "mandar", null: false
    t.bigint "user_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "busca_diaria", default: false, null: false
    t.string "quem_cota", default: "ninguem", null: false
    t.string "quem_envia", default: "pessoa", null: false
    t.string "quem_responde", default: "equipe", null: false
    t.bigint "inbox_id"
    t.datetime "aviso_ligado_em"
    t.bigint "aviso_inbox_id"
    t.index ["account_id"], name: "index_carteira_renovacao_configs_on_account_id", unique: true
    t.index ["aviso_inbox_id"], name: "index_carteira_renovacao_configs_on_aviso_inbox_id"
    t.index ["inbox_id"], name: "index_carteira_renovacao_configs_on_inbox_id"
    t.index ["pipeline_id"], name: "index_carteira_renovacao_configs_on_pipeline_id"
    t.index ["stage_id"], name: "index_carteira_renovacao_configs_on_stage_id"
    t.index ["user_id"], name: "index_carteira_renovacao_configs_on_user_id"
    t.check_constraint "dias_antes >= 1", name: "carteira_renovacao_configs_dias"
  end

  create_table "categories", force: :cascade do |t|
    t.integer "account_id", null: false
    t.integer "portal_id", null: false
    t.string "name"
    t.text "description"
    t.integer "position"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "locale", default: "en"
    t.string "slug", null: false
    t.bigint "parent_category_id"
    t.bigint "associated_category_id"
    t.string "icon", default: ""
    t.string "icon_color", default: ""
    t.index ["associated_category_id"], name: "index_categories_on_associated_category_id"
    t.index ["locale", "account_id"], name: "index_categories_on_locale_and_account_id"
    t.index ["locale"], name: "index_categories_on_locale"
    t.index ["parent_category_id"], name: "index_categories_on_parent_category_id"
    t.index ["slug", "locale", "portal_id"], name: "index_categories_on_slug_and_locale_and_portal_id", unique: true
  end

  create_table "channel_api", force: :cascade do |t|
    t.integer "account_id", null: false
    t.string "webhook_url"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "identifier"
    t.string "hmac_token"
    t.boolean "hmac_mandatory", default: false
    t.jsonb "additional_attributes", default: {}
    t.string "secret"
    t.index ["hmac_token"], name: "index_channel_api_on_hmac_token", unique: true
    t.index ["identifier"], name: "index_channel_api_on_identifier", unique: true
  end

  create_table "channel_email", force: :cascade do |t|
    t.integer "account_id", null: false
    t.string "email", null: false
    t.string "forward_to_email", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "imap_enabled", default: false
    t.string "imap_address", default: ""
    t.integer "imap_port", default: 0
    t.string "imap_login", default: ""
    t.string "imap_password", default: ""
    t.boolean "imap_enable_ssl", default: true
    t.boolean "smtp_enabled", default: false
    t.string "smtp_address", default: ""
    t.integer "smtp_port", default: 0
    t.string "smtp_login", default: ""
    t.string "smtp_password", default: ""
    t.string "smtp_domain", default: ""
    t.boolean "smtp_enable_starttls_auto", default: true
    t.string "smtp_authentication", default: "login"
    t.string "smtp_openssl_verify_mode", default: "none"
    t.boolean "smtp_enable_ssl_tls", default: false
    t.jsonb "provider_config", default: {}
    t.string "provider"
    t.boolean "verified_for_sending", default: false, null: false
    t.string "imap_authentication", default: "plain"
    t.boolean "calendar_enabled", default: false, null: false
    t.boolean "calendar_scope_granted", default: false, null: false
    t.string "calendar_identity"
    t.boolean "calendar_shared", default: false, null: false
    t.index ["account_id", "calendar_enabled"], name: "idx_channel_email_calendar_enabled"
    t.index ["email"], name: "index_channel_email_on_email", unique: true
    t.index ["forward_to_email"], name: "index_channel_email_on_forward_to_email", unique: true
  end

  create_table "channel_facebook_pages", id: :serial, force: :cascade do |t|
    t.string "page_id", null: false
    t.string "user_access_token", null: false
    t.string "page_access_token", null: false
    t.integer "account_id", null: false
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.string "instagram_id"
    t.string "provider_name"
    t.index ["page_id", "account_id"], name: "index_channel_facebook_pages_on_page_id_and_account_id", unique: true
    t.index ["page_id"], name: "index_channel_facebook_pages_on_page_id"
  end

  create_table "channel_instagram", force: :cascade do |t|
    t.string "access_token", null: false
    t.datetime "expires_at"
    t.integer "account_id", null: false
    t.string "instagram_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "provider_name"
    t.string "app_scoped_user_id"
    t.string "login", default: "instagram", null: false
    t.string "page_id"
    t.string "auth_type", default: "instagram_login", null: false
    t.string "configuration_id"
    t.index ["app_scoped_user_id"], name: "index_channel_instagram_on_app_scoped_user_id"
    t.index ["instagram_id", "account_id"], name: "index_channel_instagram_on_instagram_id_and_account_id", unique: true
  end

  create_table "channel_line", force: :cascade do |t|
    t.integer "account_id", null: false
    t.string "line_channel_id", null: false
    t.string "line_channel_secret", null: false
    t.string "line_channel_token", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["line_channel_id"], name: "index_channel_line_on_line_channel_id", unique: true
  end

  create_table "channel_sms", force: :cascade do |t|
    t.integer "account_id", null: false
    t.string "phone_number", null: false
    t.string "provider", default: "default"
    t.jsonb "provider_config", default: {}
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "secret"
    t.boolean "callback_auth_enforced", default: false, null: false
    t.index ["phone_number"], name: "index_channel_sms_on_phone_number", unique: true
  end

  create_table "channel_telegram", force: :cascade do |t|
    t.string "bot_name"
    t.integer "account_id", null: false
    t.string "bot_token", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["bot_token"], name: "index_channel_telegram_on_bot_token", unique: true
  end

  create_table "channel_tiktok", force: :cascade do |t|
    t.integer "account_id", null: false
    t.string "business_id", null: false
    t.string "access_token", null: false
    t.datetime "expires_at", null: false
    t.string "refresh_token", null: false
    t.datetime "refresh_token_expires_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "provider_name"
    t.index ["business_id"], name: "index_channel_tiktok_on_business_id", unique: true
  end

  create_table "channel_twilio_sms", force: :cascade do |t|
    t.string "phone_number"
    t.string "auth_token", null: false
    t.string "account_sid", null: false
    t.integer "account_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "medium", default: 0
    t.string "messaging_service_sid"
    t.string "api_key_sid"
    t.jsonb "content_templates", default: {}
    t.datetime "content_templates_last_updated"
    t.boolean "voice_enabled", default: false, null: false
    t.string "twiml_app_sid"
    t.string "api_key_secret"
    t.jsonb "provider_config", default: {}
    t.index ["account_sid", "phone_number"], name: "index_channel_twilio_sms_on_account_sid_and_phone_number", unique: true
    t.index ["messaging_service_sid"], name: "index_channel_twilio_sms_on_messaging_service_sid", unique: true
    t.index ["phone_number"], name: "index_channel_twilio_sms_on_phone_number", unique: true
  end

  create_table "channel_twitter_profiles", force: :cascade do |t|
    t.string "profile_id", null: false
    t.string "twitter_access_token", null: false
    t.string "twitter_access_token_secret", null: false
    t.integer "account_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "tweets_enabled", default: true
    t.index ["account_id", "profile_id"], name: "index_channel_twitter_profiles_on_account_id_and_profile_id", unique: true
  end

  create_table "channel_web_widgets", id: :serial, force: :cascade do |t|
    t.string "website_url"
    t.integer "account_id"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.string "website_token"
    t.string "widget_color", default: "#1f93ff"
    t.string "welcome_title"
    t.string "welcome_tagline"
    t.integer "feature_flags", default: 7, null: false
    t.integer "reply_time", default: 0
    t.string "hmac_token"
    t.boolean "pre_chat_form_enabled", default: false
    t.jsonb "pre_chat_form_options", default: {}
    t.boolean "hmac_mandatory", default: false
    t.boolean "continuity_via_email", default: true, null: false
    t.text "allowed_domains", default: ""
    t.string "bubble_position", default: "right", null: false
    t.string "bubble_type", default: "standard", null: false
    t.string "launcher_title", default: "", null: false
    t.datetime "site_last_seen_at"
    t.string "site_last_seen_origin"
    t.boolean "site_bubble_in_code"
    t.datetime "site_aviso_no_ar_em"
    t.index ["hmac_token"], name: "index_channel_web_widgets_on_hmac_token", unique: true
    t.index ["website_token"], name: "index_channel_web_widgets_on_website_token", unique: true
  end

  create_table "channel_whatsapp", force: :cascade do |t|
    t.integer "account_id", null: false
    t.string "phone_number", null: false
    t.string "provider", default: "default"
    t.jsonb "provider_config", default: {}
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "message_templates", default: {}
    t.datetime "message_templates_last_updated", precision: nil
    t.jsonb "phone_number_health", default: {}, null: false
    t.datetime "phone_number_health_checked_at"
    t.string "phone_number_health_error", limit: 500
    t.text "business_management_token"
    t.jsonb "calling_request", default: {}, null: false
    t.index ["phone_number"], name: "index_channel_whatsapp_on_phone_number", unique: true
    t.index ["phone_number_health_checked_at"], name: "index_channel_whatsapp_on_phone_number_health_checked_at"
  end

  create_table "companies", force: :cascade do |t|
    t.string "name", null: false
    t.string "domain"
    t.text "description"
    t.bigint "account_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "contacts_count", default: 0, null: false
    t.jsonb "additional_attributes", default: {}
    t.jsonb "custom_attributes", default: {}
    t.datetime "last_activity_at", precision: nil
    t.index "account_id, ((additional_attributes ->> 'cnpj'::text))", name: "index_companies_on_account_and_cnpj", unique: true, where: "((additional_attributes ->> 'cnpj'::text) IS NOT NULL)"
    t.index ["account_id", "domain"], name: "index_companies_on_account_and_domain", unique: true, where: "(domain IS NOT NULL)"
    t.index ["account_id"], name: "index_companies_on_account_id"
    t.index ["name", "account_id"], name: "index_companies_on_name_and_account_id"
  end

  create_table "contact_inboxes", force: :cascade do |t|
    t.bigint "contact_id"
    t.bigint "inbox_id"
    t.text "source_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "hmac_verified", default: false
    t.string "pubsub_token"
    t.index ["contact_id", "inbox_id"], name: "index_contact_inboxes_on_contact_id_and_inbox_id"
    t.index ["contact_id"], name: "index_contact_inboxes_on_contact_id"
    t.index ["inbox_id", "source_id"], name: "index_contact_inboxes_on_inbox_id_and_source_id", unique: true
    t.index ["inbox_id"], name: "index_contact_inboxes_on_inbox_id"
    t.index ["pubsub_token"], name: "index_contact_inboxes_on_pubsub_token", unique: true
    t.index ["source_id"], name: "index_contact_inboxes_on_source_id"
  end

  create_table "contacts", id: :serial, force: :cascade do |t|
    t.string "name", default: ""
    t.string "email"
    t.string "phone_number"
    t.integer "account_id", null: false
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.jsonb "additional_attributes", default: {}
    t.string "identifier"
    t.jsonb "custom_attributes", default: {}
    t.datetime "last_activity_at", precision: nil
    t.integer "contact_type", default: 0
    t.string "middle_name", default: ""
    t.string "last_name", default: ""
    t.string "location", default: ""
    t.string "country_code", default: ""
    t.boolean "blocked", default: false, null: false
    t.bigint "company_id"
    t.datetime "opted_out_at"
    t.string "opt_out_source"
    t.bigint "opted_out_by_id"
    t.datetime "customer_since"
    t.integer "relacao", limit: 2, default: 0, null: false
    t.datetime "relacao_marcada_em"
    t.bigint "relacao_marcada_por_id"
    t.index "account_id, lower((custom_attributes ->> 'waha_whatsapp_chat_id'::text))", name: "idx_contacts_account_lower_waha_whatsapp_chat_id"
    t.index "account_id, lower((custom_attributes ->> 'waha_whatsapp_jid'::text))", name: "idx_contacts_account_lower_waha_whatsapp_jid"
    t.index "account_id, lower((custom_attributes ->> 'waha_whatsapp_lid'::text))", name: "idx_contacts_account_lower_waha_whatsapp_lid"
    t.index "account_id, lower((identifier)::text)", name: "idx_contacts_account_lower_identifier"
    t.index "lower((email)::text), account_id", name: "index_contacts_on_lower_email_account_id"
    t.index "lower(translate(NORMALIZE(name, NFD), '̧̨̀́̂̃̄̆̇̈̊̋̌'::text, ''::text)) gin_trgm_ops", name: "idx_contacts_nome_sem_acento_trgm", using: :gin
    t.index ["account_id", "contact_type"], name: "index_contacts_on_account_id_and_contact_type"
    t.index ["account_id", "email", "phone_number", "identifier"], name: "index_contacts_on_nonempty_fields", where: "(((email)::text <> ''::text) OR ((phone_number)::text <> ''::text) OR ((identifier)::text <> ''::text))"
    t.index ["account_id", "last_activity_at"], name: "index_contacts_on_account_id_and_last_activity_at", order: { last_activity_at: "DESC NULLS LAST" }
    t.index ["account_id"], name: "idx_contacts_com_pesquisa", where: "(jsonb_typeof((additional_attributes -> 'pesquisas'::text)) = 'object'::text)"
    t.index ["account_id"], name: "idx_contacts_relacao_fora_do_funil", where: "(relacao <> 0)"
    t.index ["account_id"], name: "index_contacts_on_account_id"
    t.index ["account_id"], name: "index_contacts_on_account_id_opted_out", where: "(opted_out_at IS NOT NULL)"
    t.index ["account_id"], name: "index_resolved_contact_account_id", where: "(((email)::text <> ''::text) OR ((phone_number)::text <> ''::text) OR ((identifier)::text <> ''::text))"
    t.index ["blocked"], name: "index_contacts_on_blocked"
    t.index ["company_id"], name: "index_contacts_on_company_id"
    t.index ["email", "account_id"], name: "uniq_email_per_account_contact", unique: true
    t.index ["identifier", "account_id"], name: "uniq_identifier_per_account_contact", unique: true
    t.index ["name", "email", "phone_number", "identifier"], name: "index_contacts_on_name_email_phone_number_identifier", opclass: :gin_trgm_ops, using: :gin
    t.index ["phone_number", "account_id"], name: "index_contacts_on_phone_number_and_account_id"
  end

  create_table "conversa_canal_email_lido_caixas", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "inbox_id", null: false
    t.datetime "ponto_de_partida", null: false
    t.datetime "sincronizado_em"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_conversa_canal_email_lido_caixas_on_account_id"
    t.index ["inbox_id"], name: "index_conversa_canal_email_lido_caixas_on_inbox_id", unique: true
  end

  create_table "conversa_canal_email_lidos", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "inbox_id", null: false
    t.bigint "message_id", null: false
    t.bigint "uid"
    t.bigint "uidvalidity"
    t.boolean "seen_no_servidor", default: false, null: false
    t.datetime "desmarcado_no_servidor_em"
    t.datetime "sincronizado_em"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_conversa_canal_email_lidos_on_account_id"
    t.index ["inbox_id", "uid"], name: "index_conversa_canal_email_lidos_on_inbox_id_and_uid"
    t.index ["message_id"], name: "index_conversa_canal_email_lidos_on_message_id", unique: true
  end

  create_table "conversa_canal_pastas_do_email", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "conversation_id", null: false
    t.string "pasta", null: false
    t.bigint "user_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "pasta"], name: "index_conversa_canal_pastas_do_email_on_account_id_and_pasta"
    t.index ["conversation_id"], name: "index_conversa_canal_pastas_do_email_on_conversation_id", unique: true
    t.check_constraint "pasta::text = ANY (ARRAY['spam'::character varying::text, 'lixeira'::character varying::text])", name: "conversa_canal_pastas_do_email_pasta"
  end

  create_table "conversa_canal_remetentes_no_spam", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "inbox_id", null: false
    t.string "email", null: false
    t.bigint "user_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_conversa_canal_remetentes_no_spam_on_account_id"
    t.index ["inbox_id", "email"], name: "index_conversa_canal_remetentes_no_spam_on_inbox_id_and_email", unique: true
  end

  create_table "conversas_fixadas", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id", null: false
    t.bigint "conversation_id", null: false
    t.datetime "created_at", null: false
    t.index ["account_id", "user_id"], name: "index_conversas_fixadas_on_account_id_and_user_id"
    t.index ["conversation_id"], name: "index_conversas_fixadas_on_conversation_id"
    t.index ["user_id", "conversation_id"], name: "index_conversas_fixadas_on_user_id_and_conversation_id", unique: true
  end

  create_table "conversation_audience_batches", force: :cascade do |t|
    t.bigint "search_id", null: false
    t.integer "number", null: false
    t.bigint "conversation_ids", default: [], null: false, array: true
    t.integer "chars", default: 0, null: false
    t.string "status", default: "pending", null: false
    t.decimal "spent_usd", precision: 10, scale: 4, default: "0.0", null: false
    t.integer "attempts", default: 0, null: false
    t.string "error"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["search_id", "number"], name: "index_conversation_audience_batches_on_search_id_and_number", unique: true
    t.index ["search_id", "status"], name: "index_conversation_audience_batches_on_search_id_and_status"
  end

  create_table "conversation_audience_people", force: :cascade do |t|
    t.bigint "search_id", null: false
    t.bigint "contact_id", null: false
    t.bigint "conversation_id", null: false
    t.string "group", null: false
    t.text "reason"
    t.jsonb "proofs", default: [], null: false
    t.string "contact_masked"
    t.string "left_aside"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["contact_id"], name: "index_conversation_audience_people_on_contact_id"
    t.index ["conversation_id"], name: "index_conversation_audience_people_on_conversation_id"
    t.index ["search_id", "contact_id"], name: "index_conversation_audience_people_on_search_id_and_contact_id", unique: true
  end

  create_table "conversation_audience_searches", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id"
    t.text "request", null: false
    t.string "period", null: false
    t.text "answer"
    t.jsonb "plan", default: {}, null: false
    t.string "status", default: "planning", null: false
    t.string "error"
    t.integer "conversations_total", default: 0, null: false
    t.integer "conversations_read", default: 0, null: false
    t.decimal "estimate_usd", precision: 10, scale: 4
    t.decimal "ceiling_usd", precision: 10, scale: 4
    t.decimal "spent_usd", precision: 10, scale: 4, default: "0.0", null: false
    t.decimal "usd_brl", precision: 10, scale: 4
    t.bigint "campaign_import_id"
    t.datetime "started_at"
    t.datetime "finished_at"
    t.datetime "heartbeat_at"
    t.string "run_token"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "status"], name: "index_conversation_audience_searches_on_account_id_and_status"
    t.index ["account_id", "user_id", "created_at"], name: "idx_on_account_id_user_id_created_at_ccbd24423f"
    t.index ["campaign_import_id"], name: "index_conversation_audience_searches_on_campaign_import_id"
    t.index ["user_id"], name: "index_conversation_audience_searches_on_user_id"
  end

  create_table "conversation_monitor_automation_deliveries", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "monitor_id", null: false
    t.bigint "automation_rule_id", null: false
    t.bigint "conversation_id", null: false
    t.string "status", default: "pending", null: false
    t.string "skip_reason"
    t.datetime "claimed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_conversation_monitor_automation_deliveries_on_account_id"
    t.index ["automation_rule_id", "monitor_id", "conversation_id"], name: "index_monitor_automation_deliveries_unique", unique: true
    t.index ["automation_rule_id"], name: "idx_on_automation_rule_id_c6ed670e50"
    t.index ["conversation_id"], name: "idx_on_conversation_id_ea2ef1d691"
    t.index ["monitor_id"], name: "index_conversation_monitor_automation_deliveries_on_monitor_id"
    t.index ["status", "updated_at"], name: "index_monitor_automation_deliveries_sweep"
  end

  create_table "conversation_monitor_daily_usages", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.date "usage_date", null: false
    t.integer "calls_count", default: 0, null: false
    t.datetime "limit_reached_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "usage_date"], name: "index_monitor_daily_usage_unique", unique: true
    t.check_constraint "calls_count >= 0", name: "monitor_daily_usage_nonnegative"
  end

  create_table "conversation_monitor_evaluations", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "monitor_id", null: false
    t.bigint "conversation_id", null: false
    t.string "status", default: "pending", null: false
    t.bigint "input_revision", default: 0, null: false
    t.bigint "generation", default: 0, null: false
    t.bigint "requested_version"
    t.float "score"
    t.string "model"
    t.string "error_code"
    t.datetime "matched_at"
    t.datetime "evaluated_at"
    t.datetime "first_matched_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_conversation_monitor_evaluations_on_account_id"
    t.index ["conversation_id"], name: "index_conversation_monitor_evaluations_on_conversation_id"
    t.index ["monitor_id", "conversation_id"], name: "index_monitor_evaluations_unique", unique: true
    t.index ["monitor_id", "status", "conversation_id"], name: "index_monitor_evaluations_status"
    t.index ["monitor_id"], name: "index_conversation_monitor_evaluations_on_monitor_id"
  end

  create_table "conversation_monitor_scans", force: :cascade do |t|
    t.bigint "monitor_id", null: false
    t.string "kind", null: false
    t.bigint "collection_version", null: false
    t.datetime "started_at", null: false
    t.datetime "ended_at", null: false
    t.bigint "cursor", default: 0, null: false
    t.datetime "enumerated_at"
    t.datetime "cancelled_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["monitor_id", "collection_version", "kind"], name: "index_monitor_scans_version_kind", unique: true
    t.index ["monitor_id"], name: "index_monitor_scans_initial", unique: true, where: "((kind)::text = 'initial'::text)"
  end

  create_table "conversation_monitor_work_items", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "conversation_id", null: false
    t.bigint "revision", default: 0, null: false
    t.bigint "processed_revision", default: 0, null: false
    t.bigint "full_history_revision", default: 0, null: false
    t.bigint "generation", default: 0, null: false
    t.datetime "due_at"
    t.string "lease_token"
    t.datetime "lease_expires_at"
    t.integer "attempts", default: 0, null: false
    t.string "error_code"
    t.datetime "requested_at"
    t.datetime "activity_at"
    t.bigint "live_activity_revision", default: 0, null: false
    t.datetime "live_activity_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_conversation_monitor_work_items_on_account_id"
    t.index ["conversation_id"], name: "index_conversation_monitor_work_items_on_conversation_id", unique: true
    t.index ["due_at"], name: "index_monitor_work_due", where: "(due_at IS NOT NULL)"
  end

  create_table "conversation_monitors", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id"
    t.string "name", null: false
    t.text "condition", null: false
    t.string "model", null: false
    t.float "threshold", null: false
    t.datetime "history_since", null: false
    t.datetime "paused_at"
    t.datetime "resumed_at"
    t.datetime "deleted_at"
    t.bigint "data_revision", default: 0, null: false
    t.bigint "collection_version", default: 0, null: false
    t.datetime "recheck_requested_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "icon", default: "chat-3-line", null: false
    t.string "icon_color", default: "#3B82F6", null: false
    t.string "slack_channel_id"
    t.index ["account_id"], name: "index_conversation_monitors_on_account_id"
    t.index ["user_id"], name: "index_conversation_monitors_on_user_id"
  end

  create_table "conversation_outcomes", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "assistant_id", null: false
    t.bigint "conversation_id", null: false
    t.bigint "inbox_id", null: false
    t.datetime "first_captain_reply_at"
    t.datetime "last_captain_reply_at"
    t.integer "captain_reply_count", default: 0, null: false
    t.datetime "first_human_reply_at"
    t.datetime "handoff_at"
    t.string "handoff_reason_category"
    t.datetime "resolved_at"
    t.integer "csat_rating"
    t.datetime "csat_received_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "episode_trigger", default: "initial", null: false
    t.datetime "started_at", null: false
    t.datetime "ended_at"
    t.index ["account_id", "assistant_id", "handoff_at"], name: "idx_conversation_outcomes_on_assistant_handoff_at"
    t.index ["account_id", "assistant_id", "resolved_at"], name: "idx_conversation_outcomes_on_assistant_resolved_at"
    t.index ["account_id", "assistant_id", "started_at"], name: "idx_conversation_outcomes_on_assistant_started_at"
    t.index ["account_id", "conversation_id", "started_at"], name: "idx_conversation_outcomes_unique_boundary", unique: true
    t.index ["account_id", "conversation_id"], name: "idx_conversation_outcomes_initial_episode", unique: true, where: "((episode_trigger)::text = 'initial'::text)"
    t.index ["account_id", "conversation_id"], name: "idx_conversation_outcomes_open_episode", unique: true, where: "(ended_at IS NULL)"
    t.index ["account_id"], name: "index_conversation_outcomes_on_account_id"
    t.index ["assistant_id"], name: "index_conversation_outcomes_on_assistant_id"
    t.index ["conversation_id"], name: "index_conversation_outcomes_on_conversation_id"
    t.index ["inbox_id"], name: "index_conversation_outcomes_on_inbox_id"
  end

  create_table "conversation_participants", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id", null: false
    t.bigint "conversation_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_conversation_participants_on_account_id"
    t.index ["conversation_id"], name: "index_conversation_participants_on_conversation_id"
    t.index ["user_id", "conversation_id"], name: "index_conversation_participants_on_user_id_and_conversation_id", unique: true
    t.index ["user_id"], name: "index_conversation_participants_on_user_id"
  end

  create_table "conversations", id: :serial, force: :cascade do |t|
    t.integer "account_id", null: false
    t.integer "inbox_id", null: false
    t.integer "status", default: 0, null: false
    t.integer "assignee_id"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.bigint "contact_id"
    t.integer "display_id", null: false
    t.datetime "contact_last_seen_at", precision: nil
    t.datetime "agent_last_seen_at", precision: nil
    t.jsonb "additional_attributes", default: {}
    t.bigint "contact_inbox_id"
    t.uuid "uuid", default: -> { "gen_random_uuid()" }, null: false
    t.string "identifier"
    t.datetime "last_activity_at", precision: nil, default: -> { "CURRENT_TIMESTAMP" }, null: false
    t.bigint "team_id"
    t.bigint "campaign_id"
    t.datetime "snoozed_until", precision: nil
    t.jsonb "custom_attributes", default: {}
    t.datetime "assignee_last_seen_at", precision: nil
    t.datetime "first_reply_created_at", precision: nil
    t.integer "priority"
    t.bigint "sla_policy_id"
    t.datetime "waiting_since"
    t.text "cached_label_list"
    t.bigint "assignee_agent_bot_id"
    t.datetime "status_changed_at"
    t.string "ai_assignee_type"
    t.datetime "last_message_at"
    t.index "(((additional_attributes -> 'crm_entrega'::text) ->> 'tentado_em'::text)) NULLS FIRST, id", name: "idx_conversations_crm_entrega_fila", where: "((additional_attributes ->> 'crm_entrega'::text) IS NOT NULL)"
    t.index "((additional_attributes ->> 'campaign_source_ids'::text)) gin_trgm_ops", name: "idx_conversations_campaign_source_ids_trgm", using: :gin
    t.index ["account_id", "display_id"], name: "index_conversations_on_account_id_and_display_id", unique: true
    t.index ["account_id", "id"], name: "index_conversations_on_id_and_account_id"
    t.index ["account_id", "inbox_id", "status", "assignee_id"], name: "conv_acid_inbid_stat_asgnid_idx"
    t.index ["account_id", "last_message_at", "display_id"], name: "index_conversations_on_account_newest_message", order: { last_message_at: "DESC NULLS LAST", display_id: :desc }
    t.index ["account_id", "last_message_at", "display_id"], name: "index_conversations_on_account_oldest_message"
    t.index ["account_id", "status", "created_at"], name: "index_conversations_on_account_id_status_created_at"
    t.index ["account_id"], name: "index_conversations_on_account_id"
    t.index ["assignee_id", "account_id"], name: "index_conversations_on_assignee_id_and_account_id"
    t.index ["campaign_id"], name: "index_conversations_on_campaign_id"
    t.index ["contact_id"], name: "index_conversations_on_contact_id"
    t.index ["contact_inbox_id"], name: "index_conversations_on_contact_inbox_id"
    t.index ["created_at"], name: "index_conversations_on_created_at"
    t.index ["first_reply_created_at"], name: "index_conversations_on_first_reply_created_at"
    t.index ["identifier", "account_id"], name: "index_conversations_on_identifier_and_account_id"
    t.index ["inbox_id"], name: "index_conversations_on_inbox_id"
    t.index ["priority"], name: "index_conversations_on_priority"
    t.index ["sla_policy_id"], name: "index_conversations_on_sla_policy_id", where: "(sla_policy_id IS NOT NULL)"
    t.index ["status", "account_id"], name: "index_conversations_on_status_and_account_id"
    t.index ["status", "priority"], name: "index_conversations_on_status_and_priority"
    t.index ["team_id"], name: "index_conversations_on_team_id"
    t.index ["uuid"], name: "index_conversations_on_uuid", unique: true
    t.index ["waiting_since"], name: "index_conversations_on_waiting_since"
  end

  create_table "copilot_action_items", force: :cascade do |t|
    t.bigint "copilot_run_id", null: false
    t.bigint "record_id", null: false
    t.string "status", null: false
    t.string "error"
    t.integer "attempts", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["copilot_run_id", "record_id"], name: "index_copilot_action_items_on_copilot_run_id_and_record_id", unique: true
  end

  create_table "copilot_messages", force: :cascade do |t|
    t.bigint "copilot_thread_id", null: false
    t.bigint "account_id", null: false
    t.jsonb "message", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "message_type", default: 0
    t.index ["account_id"], name: "index_copilot_messages_on_account_id"
    t.index ["copilot_thread_id"], name: "index_copilot_messages_on_copilot_thread_id"
  end

  create_table "copilot_review_findings", force: :cascade do |t|
    t.bigint "copilot_run_id", null: false
    t.bigint "conversation_id", null: false
    t.string "status", null: false
    t.boolean "matched", default: false, null: false
    t.string "category"
    t.text "reason"
    t.float "screening_score"
    t.jsonb "evidence_message_ids", default: [], null: false
    t.jsonb "reviewed_message_ids", default: [], null: false
    t.boolean "history_truncated", default: false, null: false
    t.integer "attempts", default: 0, null: false
    t.string "error"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["copilot_run_id", "conversation_id"], name: "index_copilot_findings_on_run_and_conversation", unique: true
  end

  create_table "copilot_runs", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id", null: false
    t.bigint "copilot_thread_id", null: false
    t.bigint "copilot_message_id"
    t.bigint "copilot_tool_call_id"
    t.bigint "source_run_id"
    t.string "type", null: false
    t.string "status", default: "queued", null: false
    t.jsonb "context", default: {}, null: false
    t.jsonb "transcript", default: {}, null: false
    t.decimal "total_cost_usd", precision: 16, scale: 10, default: "0.0", null: false
    t.boolean "cost_complete", default: true, null: false
    t.datetime "lease_until"
    t.string "lease_token"
    t.integer "attempts", default: 0, null: false
    t.string "error"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_copilot_runs_on_account_id"
    t.index ["copilot_message_id"], name: "index_copilot_runs_on_copilot_message_id", unique: true
    t.index ["copilot_thread_id"], name: "index_copilot_runs_on_copilot_thread_id"
    t.index ["copilot_tool_call_id"], name: "index_copilot_runs_on_copilot_tool_call_id", unique: true
    t.index ["source_run_id"], name: "index_copilot_runs_on_source_run_id"
    t.index ["status"], name: "index_copilot_runs_awaiting_approval", where: "((status)::text = 'awaiting_approval'::text)"
    t.index ["status"], name: "index_copilot_runs_claimable", where: "((status)::text = ANY (ARRAY[('queued'::character varying)::text, ('running'::character varying)::text]))"
    t.index ["user_id"], name: "index_copilot_runs_on_user_id"
  end

  create_table "copilot_threads", force: :cascade do |t|
    t.string "title", null: false
    t.bigint "user_id", null: false
    t.bigint "account_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "assistant_id"
    t.index ["account_id"], name: "index_copilot_threads_on_account_id"
    t.index ["assistant_id"], name: "index_copilot_threads_on_assistant_id"
    t.index ["user_id"], name: "index_copilot_threads_on_user_id"
  end

  create_table "copilot_tool_calls", force: :cascade do |t|
    t.bigint "copilot_run_id", null: false
    t.string "call_id", null: false
    t.string "name", null: false
    t.string "status", default: "queued", null: false
    t.jsonb "arguments", default: {}, null: false
    t.jsonb "result"
    t.integer "attempts", default: 0, null: false
    t.string "error"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["copilot_run_id", "call_id"], name: "index_copilot_tool_calls_on_copilot_run_id_and_call_id", unique: true
    t.index ["status"], name: "index_copilot_tool_calls_running", where: "((status)::text = 'running'::text)"
  end

  create_table "crm_activities", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "card_id", null: false
    t.bigint "conversation_id"
    t.string "actor_type"
    t.bigint "actor_id"
    t.string "event_type", null: false
    t.jsonb "payload", default: {}, null: false
    t.datetime "created_at", null: false
    t.index ["account_id", "card_id", "created_at"], name: "idx_crm_activities_card_time"
    t.index ["account_id", "event_type", "created_at"], name: "idx_crm_activities_event_time"
    t.index ["account_id"], name: "index_crm_activities_on_account_id"
    t.index ["card_id"], name: "index_crm_activities_on_card_id"
    t.index ["conversation_id"], name: "index_crm_activities_on_conversation_id"
  end

  create_table "crm_agent_availabilities", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id", null: false
    t.jsonb "working_hours", default: {}, null: false
    t.boolean "paused", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "user_id"], name: "index_crm_agent_availabilities_on_account_id_and_user_id", unique: true
    t.index ["user_id"], name: "index_crm_agent_availabilities_on_user_id"
  end

  create_table "crm_agent_booking_links", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "booking_profile_id", null: false
    t.bigint "agent_id", null: false
    t.bigint "inbox_id"
    t.string "slug", null: false
    t.boolean "enabled", default: true, null: false
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_crm_agent_booking_links_on_account_id"
    t.index ["agent_id"], name: "index_crm_agent_booking_links_on_agent_id"
    t.index ["booking_profile_id", "agent_id"], name: "idx_crm_booking_links_profile_agent", unique: true
    t.index ["booking_profile_id"], name: "index_crm_agent_booking_links_on_booking_profile_id"
    t.index ["inbox_id"], name: "index_crm_agent_booking_links_on_inbox_id"
    t.index ["slug"], name: "index_crm_agent_booking_links_on_slug", unique: true
  end

  create_table "crm_agent_booking_profiles", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "inbox_id"
    t.string "slug", null: false
    t.string "title"
    t.text "description"
    t.integer "duration_minutes", default: 30, null: false
    t.integer "buffer_minutes", default: 0, null: false
    t.integer "booking_window_days", default: 14, null: false
    t.jsonb "working_hours", default: {}, null: false
    t.string "timezone"
    t.boolean "enabled", default: true, null: false
    t.bigint "default_pipeline_id"
    t.bigint "default_stage_id"
    t.bigint "default_assignee_id"
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "assignment_mode", default: 0, null: false
    t.integer "page_version", default: 1, null: false
    t.jsonb "locations", default: [], null: false
    t.integer "min_notice_minutes", default: 0, null: false
    t.jsonb "slot_durations", default: [], null: false
    t.string "contact_phone"
    t.string "template_key"
    t.jsonb "brand", default: {}, null: false
    t.text "invite_text"
    t.integer "invite_ttl_days", default: 7, null: false
    t.bigint "notice_inbox_id"
    t.string "notice_preset", default: "standard", null: false
    t.jsonb "notice_templates", default: {}, null: false
    t.integer "cancel_until_minutes", default: 120, null: false
    t.boolean "close_holidays", default: true, null: false
    t.string "post_meeting_mode", default: "ask", null: false
    t.bigint "post_meeting_stage_id"
    t.string "short_name"
    t.index ["account_id", "short_name"], name: "index_crm_agent_booking_profiles_on_account_and_short_name", unique: true
    t.index ["account_id"], name: "index_crm_agent_booking_profiles_on_account_id"
    t.index ["inbox_id"], name: "index_crm_agent_booking_profiles_on_inbox_id"
    t.index ["notice_inbox_id"], name: "index_crm_agent_booking_profiles_on_notice_inbox_id"
    t.index ["post_meeting_stage_id"], name: "index_crm_agent_booking_profiles_on_post_meeting_stage_id"
    t.index ["slug"], name: "index_crm_agent_booking_profiles_on_slug", unique: true
  end

  create_table "crm_ai_stage_suggestions", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "card_id", null: false
    t.bigint "from_stage_id", null: false
    t.bigint "to_stage_id", null: false
    t.decimal "confidence", precision: 5, scale: 4, null: false
    t.string "reasoning", limit: 500
    t.string "model_used", null: false
    t.integer "status", default: 0, null: false
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "status", "created_at"], name: "idx_crm_ai_suggestions_account_status_created"
    t.index ["account_id"], name: "index_crm_ai_stage_suggestions_on_account_id"
    t.index ["card_id", "status", "created_at"], name: "idx_crm_ai_suggestions_card_status_created"
    t.index ["card_id"], name: "index_crm_ai_stage_suggestions_on_card_id"
    t.index ["from_stage_id"], name: "index_crm_ai_stage_suggestions_on_from_stage_id"
    t.index ["to_stage_id"], name: "index_crm_ai_stage_suggestions_on_to_stage_id"
  end

  create_table "crm_ai_usage_events", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "pipeline_id"
    t.string "feature", null: false
    t.string "model", null: false
    t.string "reasoning_effort"
    t.integer "input_tokens", default: 0, null: false
    t.integer "cached_tokens", default: 0, null: false
    t.integer "output_tokens", default: 0, null: false
    t.decimal "cost_estimate", precision: 12, scale: 6, default: "0.0", null: false
    t.integer "latency_ms"
    t.datetime "created_at", null: false
    t.integer "cache_write_tokens", default: 0, null: false
    t.bigint "agent_id"
    t.bigint "card_id"
    t.string "chave"
    t.index ["account_id", "created_at"], name: "idx_crm_ai_usage_account_created"
    t.index ["account_id", "feature", "created_at"], name: "idx_crm_ai_usage_account_feature_created"
  end

  create_table "crm_booking_account_addresses", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "name", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_crm_booking_account_addresses_on_account_id", unique: true
    t.index ["name"], name: "index_crm_booking_account_addresses_on_name", unique: true
  end

  create_table "crm_booking_invites", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "booking_profile_id", null: false
    t.bigint "booking_link_id"
    t.bigint "contact_id", null: false
    t.bigint "card_id"
    t.bigint "conversation_id"
    t.bigint "created_by_id"
    t.bigint "meeting_id"
    t.string "code", null: false
    t.string "channel", default: "copy", null: false
    t.datetime "expires_at", null: false
    t.datetime "sent_at"
    t.datetime "first_opened_at"
    t.datetime "last_opened_at"
    t.integer "open_count", default: 0, null: false
    t.datetime "scheduled_at"
    t.datetime "canceled_at"
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "card_id"], name: "idx_crm_booking_invites_account_card"
    t.index ["account_id", "contact_id"], name: "idx_crm_booking_invites_account_contact"
    t.index ["account_id", "conversation_id"], name: "idx_crm_booking_invites_account_conversation"
    t.index ["account_id", "created_at"], name: "idx_crm_booking_invites_account_created"
    t.index ["account_id", "created_by_id"], name: "idx_crm_booking_invites_account_creator"
    t.index ["account_id", "first_opened_at"], name: "idx_crm_booking_invites_account_opened", where: "(first_opened_at IS NOT NULL)"
    t.index ["account_id", "sent_at"], name: "idx_crm_booking_invites_account_sent", where: "(sent_at IS NOT NULL)"
    t.index ["booking_link_id"], name: "index_crm_booking_invites_on_booking_link_id"
    t.index ["booking_profile_id"], name: "index_crm_booking_invites_on_booking_profile_id"
    t.index ["card_id"], name: "index_crm_booking_invites_on_card_id"
    t.index ["code"], name: "index_crm_booking_invites_on_code", unique: true
    t.index ["contact_id"], name: "index_crm_booking_invites_on_contact_id"
    t.index ["conversation_id"], name: "index_crm_booking_invites_on_conversation_id"
    t.index ["created_by_id"], name: "index_crm_booking_invites_on_created_by_id"
    t.index ["meeting_id"], name: "index_crm_booking_invites_on_meeting_id"
  end

  create_table "crm_booking_notice_stops", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "contact_id", null: false
    t.string "reason"
    t.datetime "created_at", null: false
    t.index ["account_id", "contact_id"], name: "index_crm_booking_notice_stops_on_account_id_and_contact_id", unique: true
    t.index ["contact_id"], name: "index_crm_booking_notice_stops_on_contact_id"
  end

  create_table "crm_calendar_sync_states", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "inbox_id"
    t.integer "provider", default: 0, null: false
    t.string "channel_id"
    t.string "resource_id"
    t.string "verification_token"
    t.datetime "expires_at"
    t.integer "status", default: 0, null: false
    t.datetime "last_notified_at"
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_crm_calendar_sync_states_on_account_id"
    t.index ["channel_id"], name: "index_crm_calendar_sync_states_on_channel_id"
    t.index ["expires_at"], name: "index_crm_calendar_sync_states_on_expires_at"
    t.index ["inbox_id"], name: "index_crm_calendar_sync_states_on_inbox_id", unique: true
  end

  create_table "crm_card_conversations", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "card_id", null: false
    t.bigint "conversation_id", null: false
    t.boolean "is_primary", default: false, null: false
    t.bigint "linked_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "focused_at"
    t.bigint "focused_by_id"
    t.index ["account_id", "card_id", "conversation_id"], name: "idx_crm_card_conversations_unique", unique: true
    t.index ["account_id", "card_id"], name: "idx_crm_card_conversations_card"
    t.index ["account_id", "conversation_id"], name: "idx_crm_card_conversations_conversation"
    t.index ["account_id"], name: "index_crm_card_conversations_on_account_id"
    t.index ["card_id"], name: "index_crm_card_conversations_on_card_id"
    t.index ["conversation_id"], name: "index_crm_card_conversations_on_conversation_id"
    t.index ["linked_by_id"], name: "index_crm_card_conversations_on_linked_by_id"
  end

  create_table "crm_cards", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "pipeline_id", null: false
    t.bigint "stage_id", null: false
    t.bigint "contact_id"
    t.bigint "conversation_id"
    t.bigint "inbox_id"
    t.bigint "owner_id"
    t.bigint "team_id"
    t.string "title", null: false
    t.text "description"
    t.bigint "value_cents", default: 0, null: false
    t.string "currency", default: "BRL", null: false
    t.integer "status", default: 0, null: false
    t.text "lost_reason"
    t.string "source"
    t.integer "priority", default: 1, null: false
    t.integer "score", default: 0, null: false
    t.datetime "entered_stage_at"
    t.datetime "last_activity_at"
    t.datetime "last_message_at"
    t.datetime "expected_close_at"
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "next_follow_up_at"
    t.datetime "closed_at"
    t.string "external_id"
    t.jsonb "custom_attributes", default: {}, null: false
    t.bigint "solicitante_contact_id"
    t.index "lower((title)::text) gin_trgm_ops", name: "idx_crm_cards_title_trgm", using: :gin
    t.index "lower(translate(NORMALIZE(title, NFD), '̧̨̀́̂̃̄̆̇̈̊̋̌'::text, ''::text)) gin_trgm_ops", name: "idx_crm_cards_titulo_sem_acento_trgm", using: :gin
    t.index ["account_id", "contact_id"], name: "idx_crm_cards_contact"
    t.index ["account_id", "conversation_id", "status", "id"], name: "idx_crm_cards_conversation"
    t.index ["account_id", "entered_stage_at"], name: "idx_crm_cards_entered_stage"
    t.index ["account_id", "external_id"], name: "uniq_crm_cards_external_id_per_account", unique: true, where: "(external_id IS NOT NULL)"
    t.index ["account_id", "inbox_id", "owner_id"], name: "idx_crm_cards_inbox_owner"
    t.index ["account_id", "inbox_id", "status", "id"], name: "idx_crm_cards_visible_inbox"
    t.index ["account_id", "last_message_at"], name: "idx_crm_cards_last_message"
    t.index ["account_id", "next_follow_up_at"], name: "idx_crm_cards_next_follow_up"
    t.index ["account_id", "owner_id", "status", "id"], name: "idx_crm_cards_owner"
    t.index ["account_id", "pipeline_id", "expected_close_at", "id"], name: "idx_crm_cards_calendar"
    t.index ["account_id", "pipeline_id", "stage_id", "status", "id"], name: "idx_crm_cards_board"
    t.index ["account_id", "pipeline_id", "stage_id", "status", "inbox_id", "id"], name: "idx_crm_cards_board_inbox"
    t.index ["account_id", "pipeline_id", "stage_id", "status", "next_follow_up_at", "id"], name: "idx_crm_cards_board_follow_up"
    t.index ["account_id", "pipeline_id", "stage_id", "status", "owner_id", "id"], name: "idx_crm_cards_board_owner"
    t.index ["account_id", "pipeline_id", "stage_id", "status", "priority", "id"], name: "idx_crm_cards_board_priority"
    t.index ["account_id", "pipeline_id", "stage_id", "status", "team_id", "id"], name: "idx_crm_cards_board_team"
    t.index ["account_id", "pipeline_id", "status", "closed_at"], name: "idx_crm_cards_account_pipeline_status_closed"
    t.index ["account_id", "score", "updated_at"], name: "index_crm_cards_on_account_score_updated"
    t.index ["account_id", "status", "created_at"], name: "idx_crm_cards_status_created"
    t.index ["account_id", "updated_at", "id"], name: "idx_crm_cards_account_updated"
    t.index ["account_id"], name: "index_crm_cards_on_account_id"
    t.index ["contact_id"], name: "index_crm_cards_on_contact_id"
    t.index ["conversation_id"], name: "index_crm_cards_on_conversation_id"
    t.index ["inbox_id"], name: "index_crm_cards_on_inbox_id"
    t.index ["owner_id"], name: "index_crm_cards_on_owner_id"
    t.index ["pipeline_id", "status", "score"], name: "index_crm_cards_on_pipeline_status_score"
    t.index ["pipeline_id"], name: "index_crm_cards_on_pipeline_id"
    t.index ["solicitante_contact_id", "account_id", "status"], name: "idx_crm_cards_solicitante", where: "(solicitante_contact_id IS NOT NULL)"
    t.index ["stage_id"], name: "index_crm_cards_on_stage_id"
    t.index ["team_id"], name: "index_crm_cards_on_team_id"
  end

  create_table "crm_follow_up_series", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "card_id"
    t.bigint "contact_id"
    t.bigint "company_id"
    t.bigint "conversation_id"
    t.bigint "created_by_id"
    t.string "title", null: false
    t.text "description"
    t.integer "automation_mode", default: 0, null: false
    t.integer "frequency", null: false
    t.integer "weekdays", default: [], null: false, array: true
    t.boolean "weekdays_only", default: false, null: false
    t.datetime "starts_at", null: false
    t.string "timezone", default: "UTC", null: false
    t.integer "ends_mode", default: 0, null: false
    t.date "ends_on"
    t.integer "occurrences_count"
    t.integer "status", default: 0, null: false
    t.datetime "paused_at"
    t.datetime "ended_at"
    t.integer "recipient_mode", default: 0, null: false
    t.bigint "recipient_user_ids", default: [], null: false, array: true
    t.bigint "recipient_team_id"
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "status"], name: "idx_crm_follow_up_series_account_status"
    t.index ["card_id"], name: "index_crm_follow_up_series_on_card_id"
    t.index ["company_id"], name: "index_crm_follow_up_series_on_company_id"
    t.index ["contact_id"], name: "index_crm_follow_up_series_on_contact_id"
    t.index ["conversation_id"], name: "index_crm_follow_up_series_on_conversation_id"
    t.index ["created_by_id"], name: "index_crm_follow_up_series_on_created_by_id"
    t.index ["recipient_team_id"], name: "index_crm_follow_up_series_on_recipient_team_id"
  end

  create_table "crm_follow_ups", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "card_id"
    t.bigint "conversation_id"
    t.bigint "contact_id"
    t.bigint "inbox_id"
    t.bigint "assignee_id"
    t.string "title", null: false
    t.text "description"
    t.integer "follow_up_type", default: 0, null: false
    t.integer "status", default: 0, null: false
    t.integer "automation_mode", default: 0, null: false
    t.datetime "due_at", null: false
    t.string "timezone", default: "UTC", null: false
    t.datetime "completed_at"
    t.datetime "canceled_at"
    t.bigint "created_by_id"
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "series_id"
    t.datetime "occurrence_at"
    t.integer "recipient_mode", default: 0, null: false
    t.bigint "recipient_user_ids", default: [], null: false, array: true
    t.bigint "recipient_team_id"
    t.bigint "company_id"
    t.index ["account_id", "assignee_id", "due_at", "status"], name: "idx_crm_followups_assignee_due"
    t.index ["account_id", "card_id"], name: "idx_crm_followups_card"
    t.index ["account_id", "conversation_id"], name: "idx_crm_followups_conversation"
    t.index ["account_id", "status", "due_at"], name: "idx_crm_followups_status_due"
    t.index ["account_id"], name: "index_crm_follow_ups_on_account_id"
    t.index ["assignee_id"], name: "index_crm_follow_ups_on_assignee_id"
    t.index ["card_id"], name: "index_crm_follow_ups_on_card_id"
    t.index ["company_id"], name: "index_crm_follow_ups_on_company_id"
    t.index ["contact_id"], name: "index_crm_follow_ups_on_contact_id"
    t.index ["conversation_id"], name: "index_crm_follow_ups_on_conversation_id"
    t.index ["created_by_id"], name: "index_crm_follow_ups_on_created_by_id"
    t.index ["inbox_id"], name: "index_crm_follow_ups_on_inbox_id"
    t.index ["recipient_team_id"], name: "index_crm_follow_ups_on_recipient_team_id"
    t.index ["series_id", "occurrence_at"], name: "idx_crm_followups_series_occurrence_uniq", unique: true, where: "(series_id IS NOT NULL)"
    t.index ["status", "due_at", "id"], name: "idx_crm_followups_due_processor"
    t.check_constraint "card_id IS NOT NULL OR contact_id IS NOT NULL OR company_id IS NOT NULL OR created_by_id IS NOT NULL", name: "crm_follow_ups_has_owner"
  end

  create_table "crm_google_conversion_events", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "card_id", null: false
    t.bigint "conversation_id"
    t.bigint "activity_id", null: false
    t.string "event_id", null: false
    t.string "gclid"
    t.string "conversion_name", null: false
    t.datetime "conversion_time", null: false
    t.bigint "value_cents"
    t.string "currency", limit: 3
    t.string "status", default: "ready", null: false
    t.string "skip_reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "conversion_time"], name: "idx_crm_google_conv_account_time"
    t.index ["account_id", "status"], name: "idx_crm_google_conv_account_status"
    t.index ["account_id"], name: "index_crm_google_conversion_events_on_account_id"
    t.index ["event_id"], name: "idx_crm_google_conv_event_id", unique: true
  end

  create_table "crm_inbox_agent_accesses", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "inbox_id", null: false
    t.bigint "user_id", null: false
    t.boolean "all_pipelines", default: true, null: false
    t.boolean "triage", default: true, null: false
    t.boolean "only_own", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "user_id", "inbox_id"], name: "idx_crm_inbox_agent_accesses_unique", unique: true
    t.index ["inbox_id"], name: "idx_crm_inbox_agent_accesses_inbox"
    t.index ["user_id"], name: "index_crm_inbox_agent_accesses_on_user_id"
  end

  create_table "crm_inbox_agent_pipelines", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "access_id", null: false
    t.bigint "pipeline_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["access_id", "pipeline_id"], name: "idx_crm_inbox_agent_pipelines_unique", unique: true
    t.index ["pipeline_id"], name: "index_crm_inbox_agent_pipelines_on_pipeline_id"
  end

  create_table "crm_inbox_ai_agents", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "inbox_id", null: false
    t.bigint "pipeline_id", null: false
    t.bigint "autonomia_agent_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_crm_inbox_ai_agents_on_account_id"
    t.index ["autonomia_agent_id"], name: "index_crm_inbox_ai_agents_on_autonomia_agent_id"
    t.index ["inbox_id", "pipeline_id"], name: "idx_crm_inbox_ai_agents_unique", unique: true
    t.index ["pipeline_id"], name: "index_crm_inbox_ai_agents_on_pipeline_id"
  end

  create_table "crm_inbox_settings", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "inbox_id"
    t.boolean "crm_enabled", default: false, null: false
    t.bigint "default_pipeline_id"
    t.bigint "default_stage_id"
    t.integer "visibility_mode", default: 0, null: false
    t.boolean "auto_create_card", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "subject_ai_mode", default: 0, null: false
    t.index ["account_id", "crm_enabled"], name: "index_crm_inbox_settings_on_account_id_and_crm_enabled"
    t.index ["account_id", "inbox_id"], name: "index_crm_inbox_settings_on_account_id_and_inbox_id", unique: true
    t.index ["account_id"], name: "index_crm_inbox_settings_on_account_id"
    t.index ["default_pipeline_id"], name: "index_crm_inbox_settings_on_default_pipeline_id"
    t.index ["default_stage_id"], name: "index_crm_inbox_settings_on_default_stage_id"
    t.index ["inbox_id"], name: "index_crm_inbox_settings_on_inbox_id"
  end

  create_table "crm_integration_tokens", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "name", null: false
    t.bigint "custom_role_id"
    t.bigint "account_user_id"
    t.bigint "created_by_id"
    t.datetime "last_used_at"
    t.integer "status", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_crm_integration_tokens_on_account_id"
    t.index ["account_user_id"], name: "index_crm_integration_tokens_on_account_user_id"
    t.index ["created_by_id"], name: "index_crm_integration_tokens_on_created_by_id"
    t.index ["custom_role_id"], name: "index_crm_integration_tokens_on_custom_role_id"
  end

  create_table "crm_meeting_guests", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "meeting_id", null: false
    t.bigint "contact_id"
    t.bigint "user_id"
    t.string "email"
    t.string "name"
    t.integer "guest_type", default: 0, null: false
    t.integer "rsvp_status", default: 0, null: false
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "phone_number"
    t.index ["account_id", "meeting_id", "email"], name: "idx_crm_meeting_guests_unique_email", unique: true
    t.index ["account_id", "meeting_id", "phone_number"], name: "idx_crm_meeting_guests_unique_phone", unique: true, where: "(phone_number IS NOT NULL)"
    t.index ["account_id", "meeting_id"], name: "idx_crm_meeting_guests_meeting"
    t.index ["account_id"], name: "index_crm_meeting_guests_on_account_id"
    t.index ["contact_id"], name: "idx_crm_meeting_guests_contact"
    t.index ["contact_id"], name: "index_crm_meeting_guests_on_contact_id"
    t.index ["meeting_id"], name: "index_crm_meeting_guests_on_meeting_id"
    t.index ["user_id"], name: "index_crm_meeting_guests_on_user_id"
  end

  create_table "crm_meeting_notices", force: :cascade do |t|
    t.bigint "meeting_id", null: false
    t.bigint "account_id", null: false
    t.string "kind", null: false
    t.datetime "due_at", null: false
    t.integer "status", default: 0, null: false
    t.string "skip_reason"
    t.datetime "sent_at"
    t.bigint "message_id"
    t.integer "attempts", default: 0, null: false
    t.string "error_code"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "sent_at"], name: "index_crm_meeting_notices_on_account_id_and_sent_at"
    t.index ["meeting_id", "kind"], name: "index_crm_meeting_notices_on_meeting_id_and_kind", unique: true
    t.index ["status", "due_at"], name: "index_crm_meeting_notices_on_status_and_due_at"
  end

  create_table "crm_meetings", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "card_id", null: false
    t.bigint "inbox_id"
    t.bigint "created_by_id"
    t.bigint "reminder_id"
    t.string "title", null: false
    t.text "description"
    t.datetime "starts_at", null: false
    t.datetime "ends_at", null: false
    t.string "timezone", default: "UTC", null: false
    t.integer "status", default: 0, null: false
    t.integer "provider", null: false
    t.integer "online_meeting_type", default: 0, null: false
    t.string "external_event_id"
    t.text "online_meeting_url"
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "outcome"
    t.text "outcome_notes"
    t.datetime "outcome_recorded_at"
    t.string "source"
    t.datetime "confirmed_at"
    t.integer "confirmation_status", default: 0, null: false
    t.datetime "reminders_stopped_at"
    t.bigint "conversation_id"
    t.index ["account_id", "card_id"], name: "idx_crm_meetings_card"
    t.index ["account_id", "created_at"], name: "idx_crm_meetings_account_booked", where: "(source IS NOT NULL)"
    t.index ["account_id", "created_by_id"], name: "idx_crm_meetings_created_by"
    t.index ["account_id", "inbox_id"], name: "idx_crm_meetings_inbox"
    t.index ["account_id", "outcome", "outcome_recorded_at"], name: "idx_on_account_id_outcome_outcome_recorded_at_085cfbd511"
    t.index ["account_id", "starts_at"], name: "idx_crm_meetings_starts_at"
    t.index ["account_id", "status"], name: "idx_crm_meetings_status"
    t.index ["account_id"], name: "index_crm_meetings_on_account_id"
    t.index ["card_id"], name: "index_crm_meetings_on_card_id"
    t.index ["conversation_id"], name: "index_crm_meetings_on_conversation_id"
    t.index ["created_by_id"], name: "index_crm_meetings_on_created_by_id"
    t.index ["external_event_id", "provider"], name: "idx_crm_meetings_external_unique", unique: true, where: "(external_event_id IS NOT NULL)"
    t.index ["inbox_id"], name: "index_crm_meetings_on_inbox_id"
    t.index ["reminder_id"], name: "index_crm_meetings_on_reminder_id"
  end

  create_table "crm_memoria_chaves", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "attribute_model", null: false
    t.string "chave", null: false
    t.string "rotulo"
    t.string "nivel", null: false
    t.integer "cardinalidade", default: 1, null: false
    t.boolean "item_natural", default: false, null: false
    t.boolean "identidade", default: false, null: false
    t.boolean "obrigatoria", default: false, null: false
    t.integer "validade_dias"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "attribute_model", "chave"], name: "idx_crm_memoria_chaves_unica", unique: true
  end

  create_table "crm_memoria_fatos", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "contact_id", null: false
    t.string "escopo", null: false
    t.bigint "card_id"
    t.bigint "conversation_id"
    t.string "tipo", null: false
    t.string "chave", null: false
    t.string "item_ref", default: "", null: false
    t.text "valor"
    t.jsonb "valor_json"
    t.string "fonte", null: false
    t.string "status", null: false
    t.string "situacao", null: false
    t.bigint "divergente_de_id"
    t.bigint "prova_message_ids", default: [], null: false, array: true
    t.text "prova_trecho"
    t.datetime "valido_desde", null: false
    t.datetime "vence_em"
    t.datetime "registrado_em", null: false
    t.datetime "expirado_em"
    t.integer "versao", default: 1, null: false
    t.bigint "substitui_id"
    t.boolean "travado", default: false, null: false
    t.bigint "travado_por_user_id"
    t.string "gerado_por", null: false
    t.string "idempotency_key"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "account_id, escopo, COALESCE(card_id, (0)::bigint), COALESCE(conversation_id, (0)::bigint), contact_id, chave, item_ref", name: "idx_crm_memoria_fatos_vigente", unique: true, where: "(((situacao)::text = 'vigente'::text) AND (expirado_em IS NULL) AND ((tipo)::text <> 'decisao'::text))"
    t.index ["account_id", "card_id"], name: "idx_crm_memoria_fatos_card", where: "(expirado_em IS NULL)"
    t.index ["account_id", "contact_id", "escopo"], name: "idx_crm_memoria_fatos_contato"
    t.index ["card_id"], name: "index_crm_memoria_fatos_on_card_id"
    t.index ["contact_id"], name: "index_crm_memoria_fatos_on_contact_id"
    t.index ["idempotency_key"], name: "index_crm_memoria_fatos_on_idempotency_key", unique: true, where: "(idempotency_key IS NOT NULL)"
    t.index ["prova_message_ids"], name: "idx_crm_memoria_fatos_provas", using: :gin
    t.check_constraint "cardinality(prova_message_ids) > 0 OR (fonte::text = ANY ('{pessoa_corrigiu,sistema,ferramenta_resultado}'::text[]))", name: "crm_memoria_fatos_prova"
    t.check_constraint "char_length(valor) <= 300 AND char_length(prova_trecho) <= 300", name: "crm_memoria_fatos_tamanho"
    t.check_constraint "escopo::text = 'card'::text AND card_id IS NOT NULL AND conversation_id IS NULL OR escopo::text = 'conversa'::text AND conversation_id IS NOT NULL AND card_id IS NULL OR escopo::text = 'contato'::text AND card_id IS NULL AND conversation_id IS NULL", name: "crm_memoria_fatos_escopo"
    t.check_constraint "status::text <> 'confirmado'::text OR (fonte::text = ANY ('{ferramenta_resultado,sistema,pessoa_corrigiu}'::text[]))", name: "crm_memoria_fatos_so_codigo_confirma"
    t.check_constraint "status::text = ANY ('{alegado,confirmado}'::text[])", name: "crm_memoria_fatos_status"
  end

  create_table "crm_meta_ad_frequency_windows", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "ad_account_id", null: false
    t.string "ad_id", null: false
    t.string "adset_id"
    t.integer "window_days", limit: 2, null: false
    t.date "date_end", null: false
    t.bigint "impressions", default: 0, null: false
    t.bigint "reach", default: 0, null: false
    t.decimal "frequency", precision: 10, scale: 4
    t.datetime "fetched_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "ad_account_id", "ad_id", "window_days", "date_end"], name: "idx_crm_meta_ad_freq_windows_unique", unique: true
  end

  create_table "crm_meta_ad_insights_daily", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "ad_account_id", null: false
    t.string "ad_id", null: false
    t.string "adset_id"
    t.string "campaign_id"
    t.date "date", null: false
    t.string "currency", limit: 3
    t.decimal "spend", precision: 14, scale: 2, default: "0.0", null: false
    t.bigint "impressions", default: 0, null: false
    t.bigint "reach", default: 0, null: false
    t.bigint "link_clicks", default: 0, null: false
    t.decimal "frequency", precision: 10, scale: 4
    t.integer "conversations_started", default: 0, null: false
    t.jsonb "actions", default: [], null: false
    t.string "attribution_window", null: false
    t.datetime "fetched_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "ad_account_id", "ad_id", "date"], name: "idx_crm_meta_ad_insights_daily_unique", unique: true
    t.index ["account_id", "date"], name: "idx_crm_meta_ad_insights_daily_account_date"
  end

  create_table "crm_meta_ad_links", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "conversation_id", null: false
    t.string "touch_key", null: false
    t.string "ad_account_id"
    t.string "ad_id"
    t.string "adset_id"
    t.string "campaign_id"
    t.string "origin", null: false
    t.string "certainty", null: false
    t.boolean "first_touch", default: false, null: false
    t.datetime "touched_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "ad_id"], name: "idx_crm_meta_ad_links_account_ad"
    t.index ["account_id", "touched_at"], name: "idx_crm_meta_ad_links_account_touched"
    t.index ["conversation_id", "touch_key"], name: "idx_crm_meta_ad_links_unique", unique: true
  end

  create_table "crm_meta_ad_objects", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "meta_object_id", null: false
    t.string "object_type"
    t.string "name", limit: 255
    t.string "campaign_id"
    t.string "adset_id"
    t.datetime "fetched_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "preview_url"
    t.text "thumbnail_url"
    t.string "destination_type"
    t.string "optimization_goal"
    t.index ["account_id", "meta_object_id"], name: "idx_crm_meta_ad_objects_account_object", unique: true
  end

  create_table "crm_meta_ad_placements_daily", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "ad_account_id", null: false
    t.string "ad_id", null: false
    t.date "date", null: false
    t.string "publisher_platform", null: false
    t.string "platform_position", null: false
    t.decimal "spend", precision: 14, scale: 2, default: "0.0", null: false
    t.bigint "impressions", default: 0, null: false
    t.bigint "link_clicks", default: 0, null: false
    t.integer "conversations_started", default: 0, null: false
    t.datetime "fetched_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "ad_account_id", "ad_id", "date", "publisher_platform", "platform_position"], name: "idx_crm_meta_ad_placements_daily_unique", unique: true
  end

  create_table "crm_meta_ads_comment_actions", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "network", null: false
    t.string "ad_id"
    t.string "comment_id", null: false
    t.string "action", null: false
    t.bigint "conversation_id"
    t.string "actor", null: false
    t.bigint "user_id"
    t.datetime "at", null: false
    t.datetime "attempted_at"
    t.datetime "failed_at"
    t.datetime "confirmed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "ai_decision"
    t.decimal "ai_confidence", precision: 4, scale: 3
    t.text "ai_reason"
    t.string "meta_message_id"
    t.integer "meta_error_code"
    t.integer "meta_error_subcode"
    t.index ["account_id", "network", "comment_id"], name: "idx_crm_meta_ads_comment_actions_lookup"
    t.index ["conversation_id"], name: "idx_crm_meta_ads_comment_actions_conversation"
    t.index ["network", "comment_id", "action"], name: "idx_crm_meta_ads_comment_actions_once", unique: true, where: "((action)::text = ANY (ARRAY['private_reply'::text, 'ai_seen'::text]))"
    t.index ["user_id"], name: "idx_crm_meta_ads_comment_actions_user"
  end

  create_table "crm_meta_ads_comment_cares", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "target_kind", null: false
    t.string "target_id", null: false
    t.jsonb "post_ids", default: [], null: false
    t.string "network", null: false
    t.string "status", default: "on", null: false
    t.jsonb "offer"
    t.text "note"
    t.text "message"
    t.text "para_quem"
    t.jsonb "button"
    t.jsonb "phrases", default: [], null: false
    t.text "price_reply"
    t.string "handoff", default: "assignment", null: false
    t.datetime "read_old_at"
    t.bigint "inbox_id"
    t.bigint "created_by_id"
    t.datetime "started_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "temas", default: [], null: false
    t.string "assunto_proibido"
    t.string "tom"
    t.bigint "agent_id"
    t.jsonb "modes", default: ["private"], null: false
    t.integer "public_answers_count", default: 0, null: false
    t.string "delivery", default: "direct", null: false
    t.text "invite_text"
    t.jsonb "path_texts", default: {}, null: false
    t.text "sells_text"
    t.jsonb "sells_excerpts", default: [], null: false
    t.datetime "selling_since"
    t.index ["account_id", "target_kind", "target_id"], name: "idx_crm_meta_ads_comment_cares_target", unique: true
    t.index ["agent_id"], name: "index_crm_meta_ads_comment_cares_on_agent_id"
    t.index ["created_by_id"], name: "index_crm_meta_ads_comment_cares_on_created_by_id"
    t.index ["inbox_id"], name: "index_crm_meta_ads_comment_cares_on_inbox_id"
    t.index ["post_ids"], name: "index_crm_meta_ads_comment_cares_on_post_ids", using: :gin
  end

  create_table "crm_meta_ads_comment_drafts", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "target_kind", null: false
    t.string "target_id", null: false
    t.string "caption_digest", null: false
    t.string "status", null: false
    t.text "message"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "target_kind", "target_id"], name: "idx_crm_meta_ads_comment_drafts_target", unique: true
  end

  create_table "crm_meta_ads_comment_paths", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "care_id", null: false
    t.bigint "inbox_id", null: false
    t.bigint "conversation_id"
    t.string "comment_id", null: false
    t.string "person_id"
    t.datetime "asked_at"
    t.boolean "without_button", default: false, null: false
    t.datetime "tapped_at"
    t.datetime "not_following_at"
    t.datetime "reminded_at"
    t.datetime "followed_at"
    t.datetime "file_sent_at"
    t.datetime "received_at"
    t.datetime "failed_at"
    t.datetime "working_at"
    t.string "working_by"
    t.datetime "sending_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "comment_id"], name: "idx_crm_meta_ads_comment_paths_once", unique: true
    t.index ["care_id"], name: "index_crm_meta_ads_comment_paths_on_care_id"
    t.index ["conversation_id"], name: "index_crm_meta_ads_comment_paths_on_conversation_id"
    t.index ["inbox_id", "person_id"], name: "idx_crm_meta_ads_comment_paths_person"
  end

  create_table "crm_meta_ads_comment_people", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "network", null: false
    t.string "post_id", null: false
    t.string "from_id", null: false
    t.string "comment_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "network", "post_id", "from_id"], name: "idx_crm_meta_ads_comment_people_once", unique: true
  end

  create_table "crm_meta_ads_comment_sales", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "care_id", null: false
    t.bigint "conversation_id", null: false
    t.datetime "offered_at"
    t.datetime "declined_at"
    t.datetime "wants_at"
    t.datetime "price_asked_at"
    t.datetime "alerted_at"
    t.datetime "asked_phone_again_at"
    t.datetime "contacted_at"
    t.bigint "wants_message_id"
    t.bigint "price_message_id"
    t.string "phone"
    t.string "best_time"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_crm_meta_ads_comment_sales_on_account_id"
    t.index ["care_id", "conversation_id"], name: "idx_crm_meta_ads_comment_sales_once", unique: true
    t.index ["conversation_id"], name: "idx_crm_meta_ads_comment_sales_no_phone", where: "((phone IS NULL) AND (asked_phone_again_at IS NULL) AND ((wants_at IS NOT NULL) OR (price_asked_at IS NOT NULL)))"
    t.index ["conversation_id"], name: "index_crm_meta_ads_comment_sales_on_conversation_id"
  end

  create_table "crm_meta_ads_connections", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.text "access_token"
    t.string "status", default: "active", null: false
    t.datetime "last_checked_at"
    t.string "last_error", limit: 255
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "mode", default: "token", null: false
    t.string "ad_account_id"
    t.string "ad_account_name", limit: 255
    t.string "ad_account_business_id"
    t.string "pixel_id"
    t.string "pixel_name", limit: 255
    t.jsonb "destinations", default: {}, null: false
    t.datetime "verified_at"
    t.datetime "insights_synced_at"
    t.datetime "insights_backfilled_at"
    t.string "ad_account_timezone"
    t.datetime "links_backfilled_at"
    t.jsonb "whatsapp_report", default: {}, null: false
    t.string "whatsapp_report_phone"
    t.index ["account_id"], name: "index_crm_meta_ads_connections_on_account_id", unique: true
    t.index ["ad_account_id"], name: "idx_crm_meta_ads_connections_partner_ad_account", unique: true, where: "((mode)::text = 'partner'::text)"
  end

  create_table "crm_meta_ads_created_objects", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id"
    t.string "kind", default: "ad", null: false
    t.string "idempotency_key", null: false
    t.string "status", default: "creating", null: false
    t.string "name", limit: 255
    t.string "ad_account_id"
    t.string "campaign_id"
    t.string "adset_id"
    t.string "creative_id"
    t.string "ad_id"
    t.jsonb "budget", default: {}, null: false
    t.string "error_code"
    t.datetime "activated_at"
    t.datetime "switching_at"
    t.string "request_digest", limit: 64
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "source_post_id"
    t.string "source_post_network"
    t.index ["account_id", "ad_account_id", "request_digest"], name: "idx_crm_meta_ads_created_objects_digest", unique: true, where: "((status)::text = ANY (ARRAY[('creating'::character varying)::text, ('unconfirmed'::character varying)::text, ('rollback_failed'::character varying)::text]))"
    t.index ["account_id", "ad_id"], name: "idx_crm_meta_ads_created_objects_ad"
    t.index ["account_id", "idempotency_key"], name: "idx_crm_meta_ads_created_objects_key", unique: true
    t.index ["account_id", "source_post_id"], name: "idx_crm_meta_ads_created_objects_source_post"
  end

  create_table "crm_meta_ads_lead_forms", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "page_id", null: false
    t.string "form_id", null: false
    t.string "form_name", limit: 255
    t.bigint "pipeline_id"
    t.bigint "stage_id"
    t.integer "brought_count"
    t.bigint "brought_pipeline_id"
    t.bigint "brought_stage_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "destination_set_at"
    t.index ["account_id", "form_id"], name: "index_crm_meta_ads_lead_forms_on_account_id_and_form_id", unique: true
    t.index ["brought_pipeline_id"], name: "index_crm_meta_ads_lead_forms_on_brought_pipeline_id"
    t.index ["brought_stage_id"], name: "index_crm_meta_ads_lead_forms_on_brought_stage_id"
    t.index ["pipeline_id"], name: "index_crm_meta_ads_lead_forms_on_pipeline_id"
    t.index ["stage_id"], name: "index_crm_meta_ads_lead_forms_on_stage_id"
  end

  create_table "crm_meta_ads_leads", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "leadgen_id", null: false
    t.string "page_id"
    t.string "form_id"
    t.string "ad_id"
    t.string "ad_name", limit: 255
    t.string "campaign_name", limit: 255
    t.bigint "contact_id"
    t.bigint "card_id"
    t.boolean "new_contact", default: false, null: false
    t.datetime "received_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "form_id", "received_at"], name: "idx_on_account_id_form_id_received_at_821e7bda5f"
    t.index ["account_id", "leadgen_id"], name: "index_crm_meta_ads_leads_on_account_id_and_leadgen_id", unique: true
    t.index ["account_id", "received_at"], name: "index_crm_meta_ads_leads_on_account_id_and_received_at"
    t.index ["card_id"], name: "index_crm_meta_ads_leads_on_card_id"
    t.index ["contact_id"], name: "index_crm_meta_ads_leads_on_contact_id"
  end

  create_table "crm_meta_ads_pages", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "page_id", null: false
    t.string "name", limit: 255
    t.boolean "leadgen_receiving", default: false, null: false
    t.boolean "feed_receiving", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "leadgen_receiving_since"
    t.index ["account_id", "page_id"], name: "index_crm_meta_ads_pages_on_account_id_and_page_id", unique: true
    t.index ["page_id"], name: "index_crm_meta_ads_pages_on_page_id"
  end

  create_table "crm_meta_ads_post_readings", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "network", null: false
    t.string "post_id", null: false
    t.text "description"
    t.text "correction"
    t.bigint "corrected_by_id"
    t.string "model"
    t.datetime "read_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "network", "post_id"], name: "idx_crm_meta_ads_post_readings_post", unique: true
    t.index ["corrected_by_id"], name: "index_crm_meta_ads_post_readings_on_corrected_by_id"
  end

  create_table "crm_meta_ads_sale_alerts", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id", null: false
    t.boolean "wants", default: true, null: false
    t.boolean "price", default: true, null: false
    t.boolean "direct_stopped", default: true, null: false
    t.string "phone"
    t.datetime "no_phone_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "user_id"], name: "idx_crm_meta_ads_sale_alerts_once", unique: true
    t.index ["user_id"], name: "index_crm_meta_ads_sale_alerts_on_user_id"
  end

  create_table "crm_meta_advisor_actions", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "run_id"
    t.bigint "last_run_id"
    t.date "local_date", null: false
    t.string "kind", limit: 32, null: false
    t.string "subject_key", limit: 64, null: false
    t.string "variant", limit: 32
    t.string "ad_id"
    t.integer "position", limit: 2, null: false
    t.jsonb "facts", default: {}, null: false
    t.integer "status", default: 0, null: false
    t.datetime "shown_at"
    t.datetime "opened_at"
    t.datetime "resolved_at"
    t.bigint "opened_by_id"
    t.string "opened_via", limit: 16
    t.bigint "resolved_by_id"
    t.string "resolved_via", limit: 16
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "local_date", "kind", "subject_key"], name: "idx_crm_meta_advisor_actions_unique", unique: true
    t.index ["account_id", "status", "local_date"], name: "idx_crm_meta_advisor_actions_status"
    t.index ["last_run_id"], name: "index_crm_meta_advisor_actions_on_last_run_id"
    t.index ["opened_by_id"], name: "index_crm_meta_advisor_actions_on_opened_by_id"
    t.index ["resolved_by_id"], name: "index_crm_meta_advisor_actions_on_resolved_by_id"
    t.index ["run_id"], name: "index_crm_meta_advisor_actions_on_run_id"
  end

  create_table "crm_meta_advisor_runs", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "ad_account_id", null: false
    t.date "local_date", null: false
    t.string "locale", limit: 10, null: false
    t.string "signature", limit: 64, null: false
    t.string "rules_version", limit: 16, null: false
    t.string "trigger", limit: 16, null: false
    t.jsonb "facts", default: {}, null: false
    t.jsonb "texts", default: {}, null: false
    t.jsonb "rules", default: [], null: false
    t.jsonb "decision", default: [], null: false
    t.string "writer_status", limit: 16, default: "pending", null: false
    t.string "writer_reason", limit: 32
    t.integer "writer_attempts", limit: 2, default: 0, null: false
    t.datetime "writing_started_at"
    t.datetime "retry_after"
    t.string "model", limit: 64
    t.string "prompt_version", limit: 16
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "created_at"], name: "idx_crm_meta_advisor_runs_account_created"
    t.index ["account_id", "local_date", "locale", "signature"], name: "idx_crm_meta_advisor_runs_unique", unique: true
  end

  create_table "crm_meta_conversion_events", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "pipeline_id"
    t.bigint "card_id"
    t.string "event_type", null: false
    t.string "funnel_stage_type"
    t.string "ctwa_clid"
    t.bigint "value_cents"
    t.string "currency"
    t.string "dataset_id"
    t.string "event_id", null: false
    t.integer "status", default: 0, null: false
    t.integer "http_code"
    t.text "error_message"
    t.string "source", default: "live", null: false
    t.datetime "sent_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "attribution_mode"
    t.index ["account_id", "created_at"], name: "idx_crm_meta_conv_account_created"
    t.index ["card_id"], name: "idx_crm_meta_conv_card"
    t.index ["event_id"], name: "idx_crm_meta_conv_event_id", unique: true
  end

  create_table "crm_passagens", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "conversation_id", null: false
    t.bigint "card_id"
    t.bigint "pipeline_id"
    t.string "de_type"
    t.bigint "de_id"
    t.string "de_nome"
    t.string "para_type", null: false
    t.bigint "para_id", null: false
    t.string "para_nome"
    t.string "pedida_por_type"
    t.bigint "pedida_por_id"
    t.string "pedida_por_nome"
    t.string "motivo"
    t.bigint "message_id"
    t.string "transfer_id"
    t.datetime "em", null: false
    t.datetime "devolvida_em"
    t.string "devolvida_por_type"
    t.bigint "devolvida_por_id"
    t.string "devolvida_por_nome"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "razao", limit: 500
    t.jsonb "detalhes", default: {}, null: false
    t.index ["account_id", "created_at"], name: "idx_crm_passagens_account_created"
    t.index ["card_id"], name: "index_crm_passagens_on_card_id"
    t.index ["conversation_id", "id"], name: "idx_crm_passagens_conversation"
    t.index ["conversation_id"], name: "idx_crm_passagens_abertas", where: "(devolvida_em IS NULL)"
    t.index ["pipeline_id"], name: "index_crm_passagens_on_pipeline_id"
  end

  create_table "crm_person_goals", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "pipeline_id", null: false
    t.bigint "user_id", null: false
    t.date "month", null: false
    t.bigint "target_cents", null: false
    t.string "currency", default: "BRL", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "month"], name: "idx_crm_person_goals_account_month"
    t.index ["pipeline_id", "user_id", "month"], name: "idx_crm_person_goals_unique", unique: true
    t.index ["user_id"], name: "index_crm_person_goals_on_user_id"
  end

  create_table "crm_pipeline_inboxes", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "pipeline_id", null: false
    t.bigint "inbox_id"
    t.bigint "default_stage_id"
    t.boolean "auto_create_card", default: false, null: false
    t.bigint "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "inbox_id"], name: "index_crm_pipeline_inboxes_on_account_id_and_inbox_id"
    t.index ["account_id", "pipeline_id", "inbox_id"], name: "idx_crm_pipeline_inboxes_unique", unique: true
    t.index ["account_id"], name: "index_crm_pipeline_inboxes_on_account_id"
    t.index ["created_by_id"], name: "index_crm_pipeline_inboxes_on_created_by_id"
    t.index ["default_stage_id"], name: "index_crm_pipeline_inboxes_on_default_stage_id"
    t.index ["inbox_id"], name: "index_crm_pipeline_inboxes_on_inbox_id"
    t.index ["pipeline_id"], name: "index_crm_pipeline_inboxes_on_pipeline_id"
  end

  create_table "crm_pipeline_stages", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "pipeline_id", null: false
    t.string "name", null: false
    t.text "description"
    t.string "color"
    t.integer "position", default: 0, null: false
    t.integer "win_probability", default: 0, null: false
    t.integer "wip_limit"
    t.integer "sla_seconds"
    t.integer "sla_warning_seconds"
    t.boolean "is_won_stage", default: false, null: false
    t.boolean "is_lost_stage", default: false, null: false
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "pipeline_id", "position"], name: "idx_crm_stages_account_pipeline_position"
    t.index ["account_id", "pipeline_id"], name: "index_crm_pipeline_stages_on_account_id_and_pipeline_id"
    t.index ["account_id"], name: "index_crm_pipeline_stages_on_account_id"
    t.index ["pipeline_id"], name: "index_crm_pipeline_stages_on_pipeline_id"
  end

  create_table "crm_pipelines", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "name", null: false
    t.text "description"
    t.integer "status", default: 0, null: false
    t.boolean "is_default", default: false, null: false
    t.integer "position", default: 0, null: false
    t.bigint "created_by_id"
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "counts_as_sale", default: true, null: false
    t.text "when_to_use"
    t.index ["account_id", "is_default"], name: "index_crm_pipelines_on_account_id_and_is_default"
    t.index ["account_id", "position"], name: "index_crm_pipelines_on_account_id_and_position"
    t.index ["account_id", "status"], name: "index_crm_pipelines_on_account_id_and_status"
    t.index ["account_id"], name: "index_crm_pipelines_on_account_id"
    t.index ["created_by_id"], name: "index_crm_pipelines_on_created_by_id"
  end

  create_table "crm_saved_views", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id", null: false
    t.bigint "pipeline_id"
    t.string "name", null: false
    t.integer "visibility", default: 0, null: false
    t.jsonb "config", default: {}, null: false
    t.integer "position", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "pipeline_id"], name: "idx_crm_saved_views_account_pipeline"
    t.index ["account_id", "user_id"], name: "idx_crm_saved_views_account_user"
    t.index ["account_id", "visibility"], name: "idx_crm_saved_views_account_visibility"
    t.index ["account_id"], name: "index_crm_saved_views_on_account_id"
    t.index ["pipeline_id"], name: "index_crm_saved_views_on_pipeline_id"
    t.index ["user_id"], name: "index_crm_saved_views_on_user_id"
  end

  create_table "crm_service_schedules", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "owner_type", null: false
    t.bigint "owner_id", null: false
    t.string "timezone", null: false
    t.boolean "enabled", default: true, null: false
    t.jsonb "blocks", default: [], null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "owner_type", "owner_id"], name: "idx_crm_service_schedules_owner_unique", unique: true
    t.index ["account_id"], name: "index_crm_service_schedules_on_account_id"
    t.index ["owner_type", "owner_id"], name: "index_crm_service_schedules_on_owner_type_and_owner_id"
  end

  create_table "crm_stage_automation_executions", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "card_id", null: false
    t.bigint "stage_automation_id", null: false
    t.string "trigger_token", null: false
    t.integer "status", default: 0, null: false
    t.text "error_message"
    t.jsonb "metadata", default: {}, null: false
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_crm_stage_automation_executions_on_account_id"
    t.index ["card_id", "stage_automation_id", "trigger_token"], name: "idx_crm_stage_automation_executions_unique", unique: true
    t.index ["card_id"], name: "index_crm_stage_automation_executions_on_card_id"
    t.index ["stage_automation_id"], name: "index_crm_stage_automation_executions_on_stage_automation_id"
  end

  create_table "crm_stage_automation_steps", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "stage_automation_id", null: false
    t.integer "position", default: 0, null: false
    t.integer "delay_seconds", default: 0, null: false
    t.integer "action_type", default: 0, null: false
    t.jsonb "action_config", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_crm_stage_automation_steps_on_account_id"
    t.index ["stage_automation_id", "position"], name: "idx_crm_stage_automation_steps_order"
    t.index ["stage_automation_id"], name: "index_crm_stage_automation_steps_on_stage_automation_id"
  end

  create_table "crm_stage_automations", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "pipeline_id", null: false
    t.bigint "stage_id", null: false
    t.string "name", null: false
    t.text "description"
    t.integer "trigger_event", default: 0, null: false
    t.boolean "enabled", default: true, null: false
    t.integer "position", default: 0, null: false
    t.bigint "created_by_id"
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "stage_id", "trigger_event", "position"], name: "idx_crm_stage_automations_stage_trigger"
    t.index ["account_id"], name: "index_crm_stage_automations_on_account_id"
    t.index ["created_by_id"], name: "index_crm_stage_automations_on_created_by_id"
    t.index ["pipeline_id"], name: "index_crm_stage_automations_on_pipeline_id"
    t.index ["stage_id"], name: "index_crm_stage_automations_on_stage_id"
  end

  create_table "crm_subject_decisions", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "conversation_id", null: false
    t.bigint "message_id"
    t.bigint "card_id"
    t.bigint "pipeline_id"
    t.string "action", null: false
    t.string "state", null: false
    t.string "mode", null: false
    t.string "title"
    t.float "confidence"
    t.string "decided_by"
    t.string "reason"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.bigint "touched_card_ids", array: true
    t.string "review_reason"
    t.string "jev_answer"
    t.index ["account_id", "created_at"], name: "idx_crm_subject_decisions_account_month"
    t.index ["card_id"], name: "index_crm_subject_decisions_on_card_id"
    t.index ["conversation_id", "message_id"], name: "idx_crm_subject_decisions_message", unique: true
    t.index ["conversation_id", "state"], name: "idx_crm_subject_decisions_conversation_state"
    t.index ["message_id"], name: "index_crm_subject_decisions_on_message_id"
    t.index ["pipeline_id"], name: "index_crm_subject_decisions_on_pipeline_id"
  end

  create_table "csat_survey_responses", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "conversation_id", null: false
    t.bigint "message_id", null: false
    t.integer "rating", null: false
    t.text "feedback_message"
    t.bigint "contact_id", null: false
    t.bigint "assigned_agent_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "csat_review_notes"
    t.datetime "review_notes_updated_at"
    t.bigint "review_notes_updated_by_id"
    t.index ["account_id"], name: "index_csat_survey_responses_on_account_id"
    t.index ["assigned_agent_id"], name: "index_csat_survey_responses_on_assigned_agent_id"
    t.index ["contact_id"], name: "index_csat_survey_responses_on_contact_id"
    t.index ["conversation_id"], name: "index_csat_survey_responses_on_conversation_id"
    t.index ["message_id"], name: "index_csat_survey_responses_on_message_id", unique: true
    t.index ["review_notes_updated_by_id"], name: "index_csat_survey_responses_on_review_notes_updated_by_id"
  end

  create_table "ctwa_tracked_link_clicks", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "tracked_link_id", null: false
    t.string "token", null: false
    t.jsonb "params", default: {}, null: false
    t.string "user_agent", limit: 255
    t.bigint "conversation_id"
    t.datetime "expires_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "campaign_key"
    t.string "page_url", limit: 512
    t.jsonb "lead_data", default: {}, null: false
    t.jsonb "meta_signals", default: {}, null: false
    t.index ["account_id"], name: "idx_ctwa_tracked_link_clicks_account"
    t.index ["conversation_id"], name: "idx_ctwa_tracked_link_clicks_conversation"
    t.index ["token"], name: "idx_ctwa_tracked_link_clicks_token", unique: true
    t.index ["tracked_link_id", "campaign_key"], name: "idx_ctwa_tracked_link_clicks_link_campaign"
    t.index ["tracked_link_id", "created_at"], name: "idx_ctwa_tracked_link_clicks_link_created"
    t.index ["tracked_link_id"], name: "idx_ctwa_tracked_link_clicks_link"
  end

  create_table "ctwa_tracked_links", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "inbox_id", null: false
    t.string "name", null: false
    t.string "code", null: false
    t.string "prefilled_text", default: ""
    t.integer "clicks_count", default: 0, null: false
    t.integer "conversations_count", default: 0, null: false
    t.bigint "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "usage", default: "direct", null: false
    t.jsonb "allowed_origins", default: [], null: false
    t.datetime "last_signal_at"
    t.index ["account_id"], name: "idx_ctwa_tracked_links_account"
    t.index ["code"], name: "idx_ctwa_tracked_links_code", unique: true
    t.index ["inbox_id"], name: "idx_ctwa_tracked_links_inbox"
  end

  create_table "custom_attribute_definitions", force: :cascade do |t|
    t.string "attribute_display_name"
    t.string "attribute_key"
    t.integer "attribute_display_type", default: 0
    t.integer "default_value"
    t.integer "attribute_model", default: 0
    t.bigint "account_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "attribute_description"
    t.jsonb "attribute_values", default: []
    t.string "regex_pattern"
    t.string "regex_cue"
    t.boolean "oculto_na_tela", default: false, null: false
    t.index ["account_id"], name: "index_custom_attribute_definitions_on_account_id"
    t.index ["attribute_key", "attribute_model", "account_id"], name: "attribute_key_model_index", unique: true
  end

  create_table "custom_filters", force: :cascade do |t|
    t.string "name", null: false
    t.integer "filter_type", default: 0, null: false
    t.jsonb "query", default: "{}", null: false
    t.bigint "account_id", null: false
    t.bigint "user_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_custom_filters_on_account_id"
    t.index ["user_id"], name: "index_custom_filters_on_user_id"
  end

  create_table "custom_roles", force: :cascade do |t|
    t.string "name"
    t.string "description"
    t.bigint "account_id", null: false
    t.text "permissions", default: [], array: true
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "account_id, lower(TRIM(BOTH FROM name))", name: "index_custom_roles_on_account_id_and_normalized_name", unique: true
    t.index ["account_id"], name: "index_custom_roles_on_account_id"
  end

  create_table "dashboard_apps", force: :cascade do |t|
    t.string "title", null: false
    t.jsonb "content", default: []
    t.bigint "account_id", null: false
    t.bigint "user_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_dashboard_apps_on_account_id"
    t.index ["user_id"], name: "index_dashboard_apps_on_user_id"
  end

  create_table "data_exports", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "initiated_by_id"
    t.string "name", null: false
    t.string "data_type", default: "contacts", null: false
    t.integer "status", default: 0, null: false
    t.jsonb "export_options", default: {}, null: false
    t.string "active_run_id"
    t.integer "processed_records", default: 0, null: false
    t.integer "total_records"
    t.text "error_message"
    t.datetime "started_at"
    t.datetime "completed_at"
    t.datetime "notification_sent_at"
    t.datetime "artifacts_expired_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "id"], name: "index_data_exports_on_account_id_and_id"
    t.index ["completed_at"], name: "index_data_exports_on_unexpired_completion", where: "(artifacts_expired_at IS NULL)"
    t.index ["initiated_by_id"], name: "index_data_exports_on_initiated_by_id"
  end

  create_table "data_import_errors", force: :cascade do |t|
    t.bigint "data_import_id", null: false
    t.bigint "data_import_item_id"
    t.string "source_object_type"
    t.string "source_object_id"
    t.string "error_code", null: false
    t.text "message"
    t.jsonb "details", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["data_import_id"], name: "index_data_import_errors_on_data_import_id"
    t.index ["data_import_item_id"], name: "index_data_import_errors_on_data_import_item_id"
    t.index ["source_object_type", "source_object_id"], name: "idx_data_import_errors_on_source"
  end

  create_table "data_import_items", force: :cascade do |t|
    t.bigint "data_import_id", null: false
    t.string "source_provider", null: false
    t.string "source_object_type", null: false
    t.string "source_object_id", null: false
    t.integer "status", default: 0, null: false
    t.string "chatwoot_record_type"
    t.bigint "chatwoot_record_id"
    t.integer "attempt_count", default: 0, null: false
    t.string "last_error_code"
    t.text "last_error_message"
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["chatwoot_record_type", "chatwoot_record_id"], name: "idx_data_import_items_on_record"
    t.index ["data_import_id", "id"], name: "index_pending_data_import_items", where: "(status = 0)"
    t.index ["data_import_id", "source_object_type", "source_object_id"], name: "idx_data_import_items_on_import_and_source", unique: true
    t.index ["data_import_id"], name: "index_data_import_items_on_data_import_id"
    t.index ["source_provider", "source_object_type", "source_object_id"], name: "idx_data_import_items_on_source"
  end

  create_table "data_import_mappings", force: :cascade do |t|
    t.integer "account_id", null: false
    t.bigint "data_import_id", null: false
    t.string "source_provider", null: false
    t.string "source_object_type", null: false
    t.string "source_object_id", null: false
    t.string "chatwoot_record_type", null: false
    t.bigint "chatwoot_record_id", null: false
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "source_provider", "source_object_type", "source_object_id"], name: "idx_data_import_mappings_on_account_and_source", unique: true
    t.index ["chatwoot_record_type", "chatwoot_record_id"], name: "idx_data_import_mappings_on_record"
    t.index ["data_import_id"], name: "index_data_import_mappings_on_data_import_id"
  end

  create_table "data_imports", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "data_type", null: false
    t.integer "status", default: 0, null: false
    t.text "processing_errors"
    t.integer "total_records"
    t.integer "processed_records"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "name"
    t.string "source_type"
    t.string "source_provider"
    t.jsonb "import_types", default: [], null: false
    t.integer "initiated_by_id"
    t.text "access_token"
    t.jsonb "source_metadata", default: {}, null: false
    t.jsonb "stats", default: {}, null: false
    t.jsonb "cursor", default: {}, null: false
    t.datetime "started_at"
    t.datetime "completed_at"
    t.datetime "abandoned_at"
    t.datetime "last_error_at"
    t.index ["account_id"], name: "index_data_imports_on_account_id"
    t.index ["initiated_by_id"], name: "index_data_imports_on_initiated_by_id"
    t.index ["source_provider"], name: "index_data_imports_on_source_provider"
  end

  create_table "email_campaign_import_issues", force: :cascade do |t|
    t.bigint "email_campaign_id", null: false
    t.bigint "email_campaign_import_id"
    t.integer "row_number", null: false
    t.string "raw_address", limit: 320, null: false
    t.string "reason_code", null: false
    t.string "suggestion", limit: 320
    t.datetime "created_at", null: false
    t.index ["email_campaign_id"], name: "index_email_campaign_import_issues_on_email_campaign_id"
    t.index ["email_campaign_import_id", "row_number"], name: "idx_import_issues_row", unique: true
    t.index ["email_campaign_import_id"], name: "index_email_campaign_import_issues_on_email_campaign_import_id"
  end

  create_table "email_campaign_imports", force: :cascade do |t|
    t.bigint "email_campaign_id", null: false
    t.integer "status", default: 0, null: false
    t.jsonb "result", default: {}, null: false
    t.string "error_code"
    t.datetime "completed_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "schema_resolution", default: {}, null: false
    t.index ["email_campaign_id"], name: "idx_email_campaign_imports_active", unique: true, where: "(status = ANY (ARRAY[0, 1]))"
    t.index ["email_campaign_id"], name: "index_email_campaign_imports_on_email_campaign_id"
    t.index ["status", "updated_at"], name: "index_email_campaign_imports_on_status_and_updated_at"
  end

  create_table "email_campaign_recipients", force: :cascade do |t|
    t.bigint "email_campaign_id", null: false
    t.string "name"
    t.string "email", null: false
    t.integer "status", default: 0, null: false
    t.string "ses_message_id"
    t.datetime "sent_at"
    t.text "last_error"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "attempts", default: 0, null: false
    t.datetime "last_event_at"
    t.jsonb "custom_data", default: {}, null: false
    t.string "preflight_status", default: "unchecked", null: false
    t.string "preflight_reason_code"
    t.string "preflight_suggestion", limit: 320
    t.datetime "preflight_checked_at"
    t.datetime "preflight_valid_until"
    t.bigint "contact_id"
    t.datetime "adiado_ate"
    t.index "email_campaign_id, lower((email)::text)", name: "idx_email_campaign_recipients_campaign_email", unique: true
    t.index "lower((email)::text), sent_at", name: "idx_email_campaign_recipients_lower_email_sent_at"
    t.index ["adiado_ate"], name: "idx_email_campaign_recipients_adiado_ate", where: "(adiado_ate IS NOT NULL)"
    t.index ["contact_id"], name: "index_email_campaign_recipients_on_contact_id"
    t.index ["email_campaign_id", "id"], name: "idx_recipients_preflight_unchecked", where: "((status = 0) AND ((preflight_status)::text = 'unchecked'::text))"
    t.index ["email_campaign_id", "preflight_valid_until"], name: "idx_recipients_preflight_due"
    t.index ["email_campaign_id", "sent_at"], name: "idx_email_reputation_sent_cohort", where: "(sent_at IS NOT NULL)"
    t.index ["email_campaign_id", "status"], name: "idx_email_campaign_recipients_campaign_status"
    t.index ["email_campaign_id"], name: "index_email_campaign_recipients_on_email_campaign_id"
    t.index ["ses_message_id"], name: "index_email_campaign_recipients_on_ses_message_id"
  end

  create_table "email_campaign_template_imports", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id"
    t.string "status", default: "queued", null: false
    t.string "source_kind", null: false
    t.string "source_url"
    t.jsonb "report", default: {}, null: false
    t.jsonb "blocking", default: [], null: false
    t.text "result_mjml"
    t.string "error_code"
    t.integer "attempts", default: 0, null: false
    t.datetime "locked_until"
    t.datetime "expires_at", null: false
    t.bigint "email_campaign_template_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "preview_html"
    t.jsonb "progress", default: {}, null: false
    t.jsonb "fixes", default: [], null: false
    t.jsonb "rebuilds", default: {}, null: false
    t.index ["account_id", "created_at"], name: "index_email_template_imports_on_account_and_created"
    t.index ["account_id"], name: "index_email_template_imports_one_active_per_account", unique: true, where: "((status)::text = ANY (ARRAY[('queued'::character varying)::text, ('processing'::character varying)::text]))"
    t.index ["email_campaign_template_id"], name: "index_email_template_imports_on_template"
    t.index ["expires_at"], name: "index_email_campaign_template_imports_on_expires_at"
  end

  create_table "email_campaign_templates", force: :cascade do |t|
    t.bigint "account_id"
    t.string "name", null: false
    t.text "body_mjml"
    t.text "body_html"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "category"
    t.string "thumbnail_url"
    t.index "account_id, lower((name)::text)", name: "index_email_campaign_templates_account_lower_name_unique", unique: true, where: "(account_id IS NOT NULL)"
    t.index "lower((name)::text)", name: "index_email_campaign_templates_global_lower_name_unique", unique: true, where: "(account_id IS NULL)"
    t.index ["account_id", "name"], name: "index_email_campaign_templates_on_account_id_and_name"
    t.index ["account_id"], name: "index_email_campaign_templates_on_account_id"
  end

  create_table "email_campaigns", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "sender_identity_id"
    t.string "name", null: false
    t.string "subject"
    t.string "from_name"
    t.text "body_html"
    t.string "reply_to"
    t.integer "status", default: 0, null: false
    t.datetime "scheduled_at"
    t.datetime "sent_at"
    t.integer "recipients_count", default: 0, null: false
    t.integer "sent_count", default: 0, null: false
    t.integer "failed_count", default: 0, null: false
    t.integer "suppressed_count", default: 0, null: false
    t.string "ses_configuration_set"
    t.text "last_error"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "delivered_count", default: 0, null: false
    t.integer "opened_count", default: 0, null: false
    t.integer "clicked_count", default: 0, null: false
    t.integer "bounced_count", default: 0, null: false
    t.integer "complained_count", default: 0, null: false
    t.integer "unsubscribed_count", default: 0, null: false
    t.text "body_mjml"
    t.string "preheader"
    t.string "from_email"
    t.integer "delivery_mode", default: 0, null: false
    t.bigint "sender_inbox_id"
    t.integer "ai_status", default: 0, null: false
    t.string "ai_generation_token"
    t.string "ai_provider_response_id"
    t.string "ai_error"
    t.datetime "ai_requested_at"
    t.datetime "ai_completed_at"
    t.jsonb "ai_subject_variants", default: [], null: false
    t.string "hygiene_pause_reason"
    t.jsonb "preflight_summary", default: {}, null: false
    t.string "preflight_lease_token"
    t.datetime "preflight_lease_expires_at"
    t.bigint "preflight_cursor", default: 0, null: false
    t.bigint "preflight_ceiling", default: 0, null: false
    t.jsonb "pause_reason", default: {}, null: false
    t.bigint "reply_to_inbox_id"
    t.jsonb "brand_identity", default: {}, null: false
    t.jsonb "ai_quality_warnings", default: [], null: false
    t.bigint "email_list_id"
    t.index ["account_id", "status", "scheduled_at"], name: "idx_email_campaigns_account_status_scheduled"
    t.index ["account_id"], name: "index_email_campaigns_on_account_id"
    t.index ["email_list_id"], name: "index_email_campaigns_on_email_list_id"
    t.index ["reply_to_inbox_id"], name: "index_email_campaigns_on_reply_to_inbox_id"
    t.index ["sender_identity_id"], name: "index_email_campaigns_on_sender_identity_id"
    t.index ["sender_inbox_id"], name: "index_email_campaigns_on_sender_inbox_id"
  end

  create_table "email_events", force: :cascade do |t|
    t.bigint "recipient_id", null: false
    t.integer "event_type", null: false
    t.string "url"
    t.datetime "occurred_at", null: false
    t.jsonb "payload", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["occurred_at"], name: "idx_email_events_occurred_at"
    t.index ["recipient_id", "event_type"], name: "idx_email_events_recipient_type"
    t.index ["recipient_id"], name: "index_email_events_on_recipient_id"
  end

  create_table "email_lists", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "name", null: false
    t.bigint "label_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "name"], name: "index_email_lists_on_account_id_and_name", unique: true
    t.index ["label_id"], name: "index_email_lists_on_label_id", unique: true
  end

  create_table "email_protection_maintenance_runs", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "actor_id"
    t.string "reason", limit: 200, null: false
    t.string "idempotency_key", limit: 100, null: false
    t.boolean "dry_run", default: true, null: false
    t.integer "batch_size", default: 100, null: false
    t.string "status", default: "pending", null: false
    t.string "phase", default: "events", null: false
    t.bigint "event_horizon", null: false
    t.bigint "legacy_horizon", null: false
    t.bigint "event_cursor", default: 0, null: false
    t.bigint "legacy_cursor", default: 0, null: false
    t.jsonb "counts", default: {}, null: false
    t.string "lease_token"
    t.datetime "lease_expires_at"
    t.datetime "next_dispatch_at", null: false
    t.integer "retry_count", default: 0, null: false
    t.integer "attempts", default: 0, null: false
    t.integer "enqueue_attempts", default: 0, null: false
    t.integer "error_count", default: 0, null: false
    t.string "error_code"
    t.datetime "started_at"
    t.datetime "finished_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "idempotency_key"], name: "idx_email_maintenance_idempotency", unique: true
    t.index ["account_id"], name: "index_email_protection_maintenance_runs_on_account_id"
    t.index ["status", "next_dispatch_at"], name: "idx_email_maintenance_dispatch"
    t.check_constraint "batch_size >= 1 AND batch_size <= 500", name: "email_maintenance_batch_bound"
  end

  create_table "email_provider_states", force: :cascade do |t|
    t.string "provider_key", null: false
    t.string "status", default: "unknown", null: false
    t.boolean "blocked", default: false, null: false
    t.bigint "harmful_generation", default: 0, null: false
    t.boolean "manual_block", default: false, null: false
    t.string "manual_reason"
    t.jsonb "telemetry", default: {}, null: false
    t.datetime "observed_at"
    t.datetime "checked_at"
    t.string "error_code"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["provider_key"], name: "index_email_provider_states_on_provider_key", unique: true
  end

  create_table "email_reputation_audits", force: :cascade do |t|
    t.bigint "account_id"
    t.string "provider_key"
    t.string "action", null: false
    t.bigint "actor_id"
    t.jsonb "snapshot", default: {}, null: false
    t.datetime "created_at", null: false
    t.index ["account_id", "created_at"], name: "idx_email_reputation_audits_account_time"
    t.index ["account_id"], name: "index_email_reputation_audits_on_account_id"
  end

  create_table "email_reputation_states", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "observation_generation", default: 0, null: false
    t.bigint "feedback_version", default: 0, null: false
    t.bigint "evaluated_feedback_version", default: 0, null: false
    t.datetime "evaluation_lease_until"
    t.string "evaluation_lease_token"
    t.boolean "blocked", default: false, null: false
    t.string "level", default: "unknown", null: false
    t.jsonb "current_metrics", default: {}, null: false
    t.jsonb "policy", default: {}, null: false
    t.datetime "evaluated_at"
    t.datetime "triggered_at"
    t.jsonb "trigger_snapshot", default: {}, null: false
    t.jsonb "override", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_email_reputation_states_on_account_id", unique: true
  end

  create_table "email_sender_identities", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "domain", null: false
    t.string "from_email"
    t.bigint "reply_to_inbox_id"
    t.integer "status", default: 0, null: false
    t.jsonb "dkim_records", default: [], null: false
    t.string "spf_record"
    t.string "dmarc_record"
    t.string "ses_configuration_set"
    t.string "provider", default: "ses", null: false
    t.datetime "verified_at"
    t.string "last_error"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index "account_id, lower((domain)::text)", name: "idx_email_sender_identities_account_domain", unique: true
    t.index ["account_id", "status"], name: "idx_email_sender_identities_account_status"
    t.index ["account_id"], name: "index_email_sender_identities_on_account_id"
  end

  create_table "email_suppression_events", force: :cascade do |t|
    t.bigint "email_suppression_state_id", null: false
    t.bigint "account_id", null: false
    t.bigint "origin_campaign_id"
    t.string "event_key", limit: 200, null: false
    t.string "action", null: false
    t.string "reason", null: false
    t.string "source", null: false
    t.datetime "occurred_at", null: false
    t.datetime "first_seen_at", null: false
    t.datetime "last_seen_at", null: false
    t.jsonb "metadata", default: {}, null: false
    t.datetime "created_at", null: false
    t.index ["account_id", "email_suppression_state_id", "event_key"], name: "idx_suppression_events_replay", unique: true
    t.index ["account_id"], name: "index_email_suppression_events_on_account_id"
    t.index ["email_suppression_state_id", "reason", "occurred_at"], name: "idx_suppression_events_window"
    t.index ["email_suppression_state_id"], name: "index_email_suppression_events_on_email_suppression_state_id"
  end

  create_table "email_suppression_states", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "email", null: false
    t.boolean "active", default: false, null: false
    t.string "reason"
    t.string "source"
    t.datetime "expires_at"
    t.datetime "first_seen_at"
    t.datetime "last_seen_at"
    t.integer "occurrences", default: 0, null: false
    t.bigint "origin_campaign_id"
    t.datetime "created_at", null: false
    t.index ["account_id", "email"], name: "idx_suppression_states_account_email", unique: true
    t.index ["account_id"], name: "index_email_suppression_states_on_account_id"
    t.check_constraint "email::text = lower(btrim(email::text))", name: "suppression_state_normalized_email"
  end

  create_table "email_suppressions", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "email", null: false
    t.string "reason"
    t.string "source"
    t.datetime "created_at", null: false
    t.index "account_id, lower((email)::text)", name: "idx_email_suppressions_account_email", unique: true
    t.index ["account_id"], name: "index_email_suppressions_on_account_id"
  end

  create_table "email_template_import_ai_quotas", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.date "period", null: false
    t.integer "used", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "period"], name: "index_email_import_ai_quotas_on_account_and_period", unique: true
  end

  create_table "email_templates", force: :cascade do |t|
    t.string "name", null: false
    t.text "body", null: false
    t.integer "account_id"
    t.integer "template_type", default: 1
    t.integer "locale", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "inbox_id"
    t.index ["account_id", "name", "template_type", "locale"], name: "index_email_templates_on_account_scope", unique: true, where: "((account_id IS NOT NULL) AND (inbox_id IS NULL))"
    t.index ["inbox_id", "name", "template_type", "locale"], name: "index_email_templates_on_inbox_scope", unique: true, where: "(inbox_id IS NOT NULL)"
    t.index ["inbox_id"], name: "index_email_templates_on_inbox_id"
    t.index ["name", "template_type", "locale"], name: "index_email_templates_on_installation_scope", unique: true, where: "((account_id IS NULL) AND (inbox_id IS NULL))"
  end

  create_table "envios_ao_cliente", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "contact_id", null: false
    t.datetime "enviado_em", null: false
    t.string "origem", null: false
    t.index ["account_id", "contact_id", "enviado_em"], name: "idx_envios_ao_cliente_conta_contato_quando"
    t.index ["contact_id"], name: "index_envios_ao_cliente_on_contact_id"
    t.index ["enviado_em"], name: "idx_envios_ao_cliente_enviado_em"
  end

  create_table "etiquetas_nomes", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "label_id", null: false
    t.string "nome", limit: 80, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_etiquetas_nomes_on_account_id"
    t.index ["label_id"], name: "index_etiquetas_nomes_on_label_id", unique: true
  end

  create_table "fidelidade_cupom_codigos", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "cupom_id", null: false
    t.bigint "contact_id", null: false
    t.string "codigo", limit: 20, null: false
    t.string "codigo_limpo", limit: 20, null: false
    t.datetime "enviado_em"
    t.datetime "vale_ate"
    t.integer "usos", default: 0, null: false
    t.datetime "usado_em"
    t.bigint "usado_por_id"
    t.bigint "automacao_execucao_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "codigo_limpo"], name: "idx_fidelidade_cupom_codigos_codigo", unique: true
    t.index ["contact_id"], name: "index_fidelidade_cupom_codigos_on_contact_id"
    t.index ["cupom_id", "contact_id"], name: "idx_fidelidade_cupom_codigos_pessoa", unique: true
  end

  create_table "fidelidade_cupons", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "nome", limit: 60, null: false
    t.string "oferta_tipo", null: false
    t.integer "oferta_valor"
    t.string "oferta_texto", limit: 60
    t.string "moeda"
    t.string "prefixo", limit: 8, null: false
    t.integer "validade_dias", null: false
    t.integer "limite_por_cliente", default: 1, null: false
    t.boolean "ligado", default: true, null: false
    t.bigint "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "created_at"], name: "idx_fidelidade_cupons_conta"
  end

  create_table "fidelidade_movimentos", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "contact_id", null: false
    t.bigint "programa_id", null: false
    t.string "tipo", null: false
    t.integer "quantos", null: false
    t.integer "vez", default: 1, null: false
    t.string "origem_type"
    t.bigint "origem_id"
    t.bigint "user_id"
    t.bigint "valor_centavos"
    t.string "moeda"
    t.string "motivo", limit: 60
    t.datetime "vence_em"
    t.integer "restante", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "idx_fidelidade_movimentos_conta"
    t.index ["contact_id", "created_at"], name: "idx_fidelidade_movimentos_pessoa"
    t.index ["programa_id", "contact_id", "origem_type", "origem_id", "tipo", "vez"], name: "idx_fidelidade_movimentos_origem", unique: true, where: "(((tipo)::text = 'compra'::text) OR ((tipo)::text = 'estorno'::text))"
    t.index ["programa_id", "tipo", "created_at"], name: "idx_fidelidade_movimentos_programa_tipo"
    t.index ["vence_em"], name: "idx_fidelidade_movimentos_a_vencer", where: "((restante > 0) AND (vence_em IS NOT NULL))"
  end

  create_table "fidelidade_programas", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "tipo", null: false
    t.bigint "a_cada_centavos", null: false
    t.string "moeda", default: "BRL", null: false
    t.integer "ganha", null: false
    t.integer "meta", null: false
    t.string "premio", limit: 80, null: false
    t.integer "validade_meses"
    t.boolean "ligado", default: true, null: false
    t.datetime "ligado_em"
    t.bigint "created_by_id"
    t.bigint "updated_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_fidelidade_programas_on_account_id", unique: true
  end

  create_table "fidelidade_saldos", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "contact_id", null: false
    t.bigint "programa_id", null: false
    t.integer "saldo", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "idx_fidelidade_saldos_conta"
    t.index ["contact_id"], name: "index_fidelidade_saldos_on_contact_id"
    t.index ["programa_id", "contact_id"], name: "idx_fidelidade_saldos_pessoa", unique: true
    t.index ["programa_id", "saldo"], name: "idx_fidelidade_saldos_saldo"
  end

  create_table "folders", force: :cascade do |t|
    t.integer "account_id", null: false
    t.integer "category_id", null: false
    t.string "name"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "horarios_de_resposta", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "contact_id", null: false
    t.integer "por_hora", null: false, array: true
    t.integer "respostas", default: 0, null: false
    t.integer "hora", limit: 2
    t.datetime "calculado_em", null: false
    t.index ["account_id", "contact_id"], name: "idx_horarios_de_resposta_contato", unique: true
    t.index ["contact_id"], name: "index_horarios_de_resposta_on_contact_id"
  end

  create_table "idempotency_keys", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "key", null: false
    t.string "request_fingerprint", null: false
    t.integer "response_status"
    t.jsonb "response_body"
    t.integer "state", default: 0, null: false
    t.datetime "created_at", null: false
    t.index ["account_id", "key"], name: "uniq_idempotency_keys_per_account", unique: true
    t.index ["account_id"], name: "index_idempotency_keys_on_account_id"
    t.index ["created_at"], name: "idx_idempotency_keys_created_at"
  end

  create_table "inbox_assignment_policies", force: :cascade do |t|
    t.bigint "inbox_id", null: false
    t.bigint "assignment_policy_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["assignment_policy_id"], name: "index_inbox_assignment_policies_on_assignment_policy_id"
    t.index ["inbox_id"], name: "index_inbox_assignment_policies_on_inbox_id", unique: true
  end

  create_table "inbox_capacity_limits", force: :cascade do |t|
    t.bigint "agent_capacity_policy_id", null: false
    t.bigint "inbox_id", null: false
    t.integer "conversation_limit", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["agent_capacity_policy_id", "inbox_id"], name: "idx_on_agent_capacity_policy_id_inbox_id_71c7ec4caf", unique: true
    t.index ["agent_capacity_policy_id"], name: "index_inbox_capacity_limits_on_agent_capacity_policy_id"
    t.index ["inbox_id"], name: "index_inbox_capacity_limits_on_inbox_id"
  end

  create_table "inbox_members", id: :serial, force: :cascade do |t|
    t.integer "user_id", null: false
    t.integer "inbox_id", null: false
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.index ["inbox_id", "user_id"], name: "index_inbox_members_on_inbox_id_and_user_id", unique: true
    t.index ["inbox_id"], name: "index_inbox_members_on_inbox_id"
  end

  create_table "inboxes", id: :serial, force: :cascade do |t|
    t.integer "channel_id", null: false
    t.integer "account_id", null: false
    t.string "name", null: false
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.string "channel_type"
    t.boolean "enable_auto_assignment", default: true
    t.boolean "greeting_enabled", default: false
    t.string "greeting_message"
    t.string "email_address"
    t.boolean "working_hours_enabled", default: false
    t.string "out_of_office_message"
    t.string "timezone", default: "UTC"
    t.boolean "enable_email_collect", default: true
    t.boolean "csat_survey_enabled", default: false
    t.boolean "allow_messages_after_resolved", default: true
    t.jsonb "auto_assignment_config", default: {}
    t.boolean "lock_to_single_conversation", default: false, null: false
    t.bigint "portal_id"
    t.integer "sender_name_type", default: 0, null: false
    t.string "business_name"
    t.jsonb "csat_config", default: {}, null: false
    t.index ["account_id"], name: "index_inboxes_on_account_id"
    t.index ["channel_id", "channel_type"], name: "index_inboxes_on_channel_id_and_channel_type"
    t.index ["portal_id"], name: "index_inboxes_on_portal_id"
  end

  create_table "instagram_portas", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "inbox_id", null: false
    t.string "tipo", null: false
    t.boolean "ligada", default: false, null: false
    t.text "mensagem"
    t.string "codigo"
    t.string "arroba"
    t.string "ad_id"
    t.jsonb "perguntas", default: [], null: false
    t.jsonb "sugestao", default: [], null: false
    t.jsonb "antes"
    t.string "estado", default: "rascunho", null: false
    t.string "erro_codigo"
    t.integer "tentativas", default: 0, null: false
    t.datetime "publicada_em"
    t.integer "chegadas_count", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "ad_id"], name: "idx_instagram_portas_do_anuncio", unique: true, where: "(ad_id IS NOT NULL)"
    t.index ["account_id"], name: "index_instagram_portas_on_account_id"
    t.index ["codigo"], name: "index_instagram_portas_on_codigo", unique: true
    t.index ["inbox_id", "tipo"], name: "idx_instagram_portas_da_caixa", unique: true, where: "(ad_id IS NULL)"
    t.index ["inbox_id"], name: "index_instagram_portas_on_inbox_id"
  end

  create_table "installation_configs", force: :cascade do |t|
    t.string "name", null: false
    t.jsonb "serialized_value", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "locked", default: true, null: false
    t.index ["name", "created_at"], name: "index_installation_configs_on_name_and_created_at", unique: true
    t.index ["name"], name: "index_installation_configs_on_name", unique: true
  end

  create_table "integrations_hooks", force: :cascade do |t|
    t.integer "status", default: 1
    t.integer "inbox_id"
    t.integer "account_id"
    t.string "app_id"
    t.integer "hook_type", default: 0
    t.string "reference_id"
    t.string "access_token"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "settings", default: {}
  end

  create_table "labels", force: :cascade do |t|
    t.string "title"
    t.text "description"
    t.string "color", default: "#1f93ff", null: false
    t.boolean "show_on_sidebar"
    t.bigint "account_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "show_on_conversation_list", default: false, null: false
    t.index ["account_id"], name: "index_labels_on_account_id"
    t.index ["title", "account_id"], name: "index_labels_on_title_and_account_id", unique: true
  end

  create_table "leaves", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id", null: false
    t.date "start_date", null: false
    t.date "end_date", null: false
    t.integer "leave_type", default: 0, null: false
    t.integer "status", default: 0, null: false
    t.text "reason"
    t.bigint "approved_by_id"
    t.datetime "approved_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "status"], name: "index_leaves_on_account_id_and_status"
    t.index ["account_id"], name: "index_leaves_on_account_id"
    t.index ["approved_by_id"], name: "index_leaves_on_approved_by_id"
    t.index ["user_id"], name: "index_leaves_on_user_id"
  end

  create_table "macros", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "name", null: false
    t.integer "visibility", default: 0
    t.bigint "created_by_id"
    t.bigint "updated_by_id"
    t.jsonb "actions", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_macros_on_account_id"
  end

  create_table "mcp_integration_tokens", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "custom_role_id"
    t.bigint "account_user_id"
    t.bigint "created_by_id"
    t.string "identity_subject", null: false
    t.string "name", null: false
    t.text "scopes", default: [], null: false, array: true
    t.datetime "last_used_at"
    t.integer "status", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "identity_subject"], name: "idx_mcp_tokens_account_subject", unique: true
    t.index ["account_id"], name: "index_mcp_integration_tokens_on_account_id"
    t.index ["account_user_id"], name: "index_mcp_integration_tokens_on_account_user_id"
    t.index ["created_by_id"], name: "index_mcp_integration_tokens_on_created_by_id"
    t.index ["custom_role_id"], name: "index_mcp_integration_tokens_on_custom_role_id"
  end

  create_table "mentions", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "conversation_id", null: false
    t.bigint "account_id", null: false
    t.datetime "mentioned_at", precision: nil, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_mentions_on_account_id"
    t.index ["conversation_id"], name: "index_mentions_on_conversation_id"
    t.index ["user_id", "conversation_id"], name: "index_mentions_on_user_id_and_conversation_id", unique: true
    t.index ["user_id"], name: "index_mentions_on_user_id"
  end

  create_table "messages", id: :serial, force: :cascade do |t|
    t.text "content"
    t.integer "account_id", null: false
    t.integer "inbox_id", null: false
    t.integer "conversation_id", null: false
    t.integer "message_type", null: false
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.boolean "private", default: false, null: false
    t.integer "status", default: 0
    t.text "source_id"
    t.integer "content_type", default: 0, null: false
    t.json "content_attributes", default: {}
    t.string "sender_type"
    t.bigint "sender_id"
    t.jsonb "external_source_ids", default: {}
    t.jsonb "additional_attributes", default: {}
    t.text "processed_message_content"
    t.jsonb "sentiment", default: {}
    t.index "((additional_attributes -> 'campaign_id'::text))", name: "index_messages_on_additional_attributes_campaign_id", using: :gin
    t.index "((additional_attributes ->> 'convite_uid_sha256'::text))", name: "index_messages_on_convite_uid_sha256", where: "((additional_attributes ->> 'convite_uid_sha256'::text) IS NOT NULL)"
    t.index "lower(translate(NORMALIZE(content, NFD), '̧̨̀́̂̃̄̆̇̈̊̋̌'::text, ''::text)) gin_trgm_ops", name: "idx_messages_conteudo_sem_acento_trgm", using: :gin
    t.index ["account_id", "content_type", "created_at"], name: "idx_messages_account_content_created"
    t.index ["account_id", "created_at", "message_type"], name: "index_messages_on_account_created_type"
    t.index ["account_id", "inbox_id"], name: "index_messages_on_account_id_and_inbox_id"
    t.index ["account_id"], name: "index_messages_on_account_id"
    t.index ["content"], name: "index_messages_on_content", opclass: :gin_trgm_ops, using: :gin
    t.index ["conversation_id", "account_id", "created_at"], name: "index_messages_on_conv_account_created_desc", order: { created_at: :desc }
    t.index ["conversation_id", "account_id", "message_type", "created_at"], name: "index_messages_on_conversation_account_type_created"
    t.index ["conversation_id"], name: "index_messages_on_conversation_id"
    t.index ["created_at"], name: "index_messages_on_created_at"
    t.index ["inbox_id"], name: "index_messages_on_inbox_id"
    t.index ["sender_type", "sender_id", "created_at"], name: "index_messages_on_sender_and_created"
    t.index ["sender_type", "sender_id"], name: "index_messages_on_sender_type_and_sender_id"
    t.index ["source_id"], name: "index_messages_on_source_id"
  end

  create_table "notes", force: :cascade do |t|
    t.text "content", null: false
    t.bigint "account_id", null: false
    t.bigint "contact_id", null: false
    t.bigint "user_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_notes_on_account_id"
    t.index ["contact_id"], name: "index_notes_on_contact_id"
    t.index ["user_id"], name: "index_notes_on_user_id"
  end

  create_table "notification_settings", force: :cascade do |t|
    t.integer "account_id"
    t.integer "user_id"
    t.integer "email_flags", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "push_flags", default: 0, null: false
    t.index ["account_id", "user_id"], name: "by_account_user", unique: true
  end

  create_table "notification_subscriptions", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.integer "subscription_type", null: false
    t.jsonb "subscription_attributes", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "identifier"
    t.index ["identifier"], name: "index_notification_subscriptions_on_identifier", unique: true
    t.index ["user_id"], name: "index_notification_subscriptions_on_user_id"
  end

  create_table "notifications", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id", null: false
    t.integer "notification_type", null: false
    t.string "primary_actor_type", null: false
    t.bigint "primary_actor_id", null: false
    t.string "secondary_actor_type"
    t.bigint "secondary_actor_id"
    t.datetime "read_at", precision: nil
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "snoozed_until"
    t.datetime "last_activity_at", default: -> { "CURRENT_TIMESTAMP" }
    t.jsonb "meta", default: {}
    t.index ["account_id"], name: "index_notifications_on_account_id"
    t.index ["last_activity_at"], name: "index_notifications_on_last_activity_at"
    t.index ["primary_actor_type", "primary_actor_id"], name: "uniq_primary_actor_per_account_notifications"
    t.index ["secondary_actor_type", "secondary_actor_id"], name: "uniq_secondary_actor_per_account_notifications"
    t.index ["user_id", "account_id", "snoozed_until", "read_at"], name: "idx_notifications_performance"
    t.index ["user_id"], name: "index_notifications_on_user_id"
  end

  create_table "oauth_access_grants", force: :cascade do |t|
    t.bigint "resource_owner_id", null: false
    t.bigint "application_id", null: false
    t.bigint "account_id", null: false
    t.string "token", null: false
    t.integer "expires_in", null: false
    t.text "redirect_uri", null: false
    t.string "scopes", default: "", null: false
    t.string "code_challenge"
    t.string "code_challenge_method"
    t.datetime "created_at", null: false
    t.datetime "revoked_at"
    t.boolean "all_accounts", default: false, null: false
    t.index ["application_id"], name: "index_oauth_access_grants_on_application_id"
    t.index ["resource_owner_id"], name: "index_oauth_access_grants_on_resource_owner_id"
    t.index ["token"], name: "index_oauth_access_grants_on_token", unique: true
  end

  create_table "oauth_access_tokens", force: :cascade do |t|
    t.bigint "resource_owner_id"
    t.bigint "application_id", null: false
    t.bigint "account_id", null: false
    t.string "token", null: false
    t.string "refresh_token"
    t.integer "expires_in"
    t.string "scopes"
    t.datetime "created_at", null: false
    t.datetime "revoked_at"
    t.boolean "all_accounts", default: false, null: false
    t.index ["application_id"], name: "index_oauth_access_tokens_on_application_id"
    t.index ["refresh_token"], name: "index_oauth_access_tokens_on_refresh_token", unique: true
    t.index ["resource_owner_id"], name: "index_oauth_access_tokens_on_resource_owner_id"
    t.index ["token"], name: "index_oauth_access_tokens_on_token", unique: true
  end

  create_table "oauth_applications", force: :cascade do |t|
    t.string "name", null: false
    t.string "uid", null: false
    t.string "secret"
    t.text "redirect_uri", null: false
    t.string "scopes", default: "", null: false
    t.boolean "confidential", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["uid"], name: "index_oauth_applications_on_uid", unique: true
  end

  create_table "platform_app_permissibles", force: :cascade do |t|
    t.bigint "platform_app_id", null: false
    t.string "permissible_type", null: false
    t.bigint "permissible_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["permissible_type", "permissible_id"], name: "index_platform_app_permissibles_on_permissibles"
    t.index ["platform_app_id", "permissible_id", "permissible_type"], name: "unique_permissibles_index", unique: true
    t.index ["platform_app_id"], name: "index_platform_app_permissibles_on_platform_app_id"
  end

  create_table "platform_apps", force: :cascade do |t|
    t.string "name", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "platform_banners", force: :cascade do |t|
    t.text "banner_message", null: false
    t.integer "banner_type", default: 0, null: false
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "title"
    t.string "video_url"
    t.string "agente"
    t.string "botao"
  end

  create_table "portals", force: :cascade do |t|
    t.integer "account_id", null: false
    t.string "name", null: false
    t.string "slug", null: false
    t.string "custom_domain"
    t.string "color"
    t.string "homepage_link"
    t.string "page_title"
    t.text "header_text"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.jsonb "config", default: {"allowed_locales" => ["en"]}
    t.boolean "archived", default: false
    t.bigint "channel_web_widget_id"
    t.jsonb "ssl_settings", default: {}, null: false
    t.index ["channel_web_widget_id"], name: "index_portals_on_channel_web_widget_id"
    t.index ["custom_domain"], name: "index_portals_on_custom_domain", unique: true
    t.index ["slug"], name: "index_portals_on_slug", unique: true
  end

  create_table "portals_members", id: false, force: :cascade do |t|
    t.bigint "portal_id", null: false
    t.bigint "user_id", null: false
    t.index ["portal_id", "user_id"], name: "index_portals_members_on_portal_id_and_user_id", unique: true
    t.index ["portal_id"], name: "index_portals_members_on_portal_id"
    t.index ["user_id"], name: "index_portals_members_on_user_id"
  end

  create_table "relacionamentos_campos_preenchidos", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "campaign_import_row_id", null: false
    t.bigint "contact_id"
    t.string "campo", null: false
    t.string "valor_posto_hash", null: false
    t.integer "tipo_anterior", limit: 2
    t.datetime "devolvido_em"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_relacionamentos_campos_preenchidos_on_account_id"
    t.index ["campaign_import_row_id", "campo"], name: "idx_rel_campos_preenchidos_linha_campo", unique: true
    t.index ["contact_id"], name: "index_relacionamentos_campos_preenchidos_on_contact_id"
  end

  create_table "relacionamentos_compras", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "contact_id", null: false
    t.integer "quantas", null: false
    t.datetime "primeira_em", null: false
    t.datetime "ultima_em", null: false
    t.bigint "total_brl_cents", default: 0, null: false
    t.jsonb "por_moeda", default: [], null: false
    t.string "grupo", null: false
    t.datetime "grupo_desde", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "grupo"], name: "idx_relacionamentos_compras_conta_grupo"
    t.index ["account_id", "total_brl_cents"], name: "idx_relacionamentos_compras_conta_total"
    t.index ["account_id", "ultima_em"], name: "idx_relacionamentos_compras_conta_ultima"
    t.index ["contact_id"], name: "index_relacionamentos_compras_on_contact_id", unique: true
  end

  create_table "relacionamentos_documentos", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "contact_id"
    t.bigint "company_id"
    t.string "tipo", null: false
    t.string "valor", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "tipo", "valor"], name: "idx_relacionamentos_documentos_busca"
    t.index ["company_id", "tipo"], name: "idx_relacionamentos_documentos_da_empresa", unique: true, where: "(company_id IS NOT NULL)"
    t.index ["contact_id", "tipo"], name: "idx_relacionamentos_documentos_da_pessoa", unique: true, where: "(contact_id IS NOT NULL)"
    t.check_constraint "num_nonnulls(contact_id, company_id) = 1", name: "relacionamentos_documentos_dono"
    t.check_constraint "tipo::text = 'cnpj'::text OR contact_id IS NOT NULL", name: "relacionamentos_documentos_cpf_so_de_pessoa"
    t.check_constraint "tipo::text = ANY ('{cpf,cnpj}'::text[])", name: "relacionamentos_documentos_tipo"
  end

  create_table "related_categories", force: :cascade do |t|
    t.bigint "category_id"
    t.bigint "related_category_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["category_id", "related_category_id"], name: "index_related_categories_on_category_id_and_related_category_id", unique: true
    t.index ["related_category_id", "category_id"], name: "index_related_categories_on_related_category_id_and_category_id", unique: true
  end

  create_table "reporting_events", force: :cascade do |t|
    t.string "name"
    t.float "value"
    t.integer "account_id"
    t.integer "inbox_id"
    t.integer "user_id"
    t.integer "conversation_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.float "value_in_business_hours"
    t.datetime "event_start_time", precision: nil
    t.datetime "event_end_time", precision: nil
    t.index ["account_id", "created_at"], name: "index_reporting_events_on_account_id_and_created_at"
    t.index ["account_id", "name", "created_at"], name: "reporting_events__account_id__name__created_at"
    t.index ["account_id", "name", "inbox_id", "created_at"], name: "index_reporting_events_for_response_distribution"
    t.index ["account_id"], name: "index_reporting_events_on_account_id"
    t.index ["conversation_id"], name: "index_reporting_events_on_conversation_id"
    t.index ["created_at"], name: "index_reporting_events_on_created_at"
    t.index ["inbox_id"], name: "index_reporting_events_on_inbox_id"
    t.index ["name"], name: "index_reporting_events_on_name"
    t.index ["user_id"], name: "index_reporting_events_on_user_id"
  end

  create_table "reporting_events_rollups", force: :cascade do |t|
    t.integer "account_id", null: false
    t.date "date", null: false
    t.string "dimension_type", null: false
    t.bigint "dimension_id", null: false
    t.string "metric", null: false
    t.bigint "count", default: 0, null: false
    t.float "sum_value", default: 0.0, null: false
    t.float "sum_value_business_hours", default: 0.0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "date", "dimension_type", "dimension_id", "metric"], name: "index_rollup_unique_key", unique: true
    t.index ["account_id", "dimension_type", "date"], name: "index_rollup_summary"
    t.index ["account_id", "metric", "date"], name: "index_rollup_timeseries"
  end

  create_table "shopify_custom_apps", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.string "shop_domain", null: false
    t.string "client_id", null: false
    t.text "client_secret", null: false
    t.text "install_url", null: false
    t.boolean "enabled", default: true, null: false
    t.integer "installation_generation", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_shopify_custom_apps_on_account_id", unique: true
    t.index ["client_id"], name: "index_shopify_custom_apps_on_client_id", unique: true
    t.index ["shop_domain"], name: "index_shopify_custom_apps_on_shop_domain", unique: true
  end

  create_table "sla_events", force: :cascade do |t|
    t.bigint "applied_sla_id", null: false
    t.bigint "conversation_id", null: false
    t.bigint "account_id", null: false
    t.bigint "sla_policy_id", null: false
    t.bigint "inbox_id", null: false
    t.integer "event_type"
    t.jsonb "meta", default: {}
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_sla_events_on_account_id"
    t.index ["applied_sla_id"], name: "index_sla_events_on_applied_sla_id"
    t.index ["conversation_id"], name: "index_sla_events_on_conversation_id"
    t.index ["inbox_id"], name: "index_sla_events_on_inbox_id"
    t.index ["sla_policy_id"], name: "index_sla_events_on_sla_policy_id"
  end

  create_table "sla_policies", force: :cascade do |t|
    t.string "name", null: false
    t.float "first_response_time_threshold"
    t.float "next_response_time_threshold"
    t.boolean "only_during_business_hours", default: false
    t.bigint "account_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "description"
    t.float "resolution_time_threshold"
    t.boolean "exclude_groups", default: true, null: false
    t.boolean "ai_skip_natural_pause", default: true, null: false
    t.jsonb "auto_apply", default: {}, null: false
    t.index ["account_id"], name: "index_sla_policies_on_account_id"
  end

  create_table "taggings", id: :serial, force: :cascade do |t|
    t.integer "tag_id"
    t.string "taggable_type"
    t.integer "taggable_id"
    t.string "tagger_type"
    t.integer "tagger_id"
    t.string "context", limit: 128
    t.datetime "created_at", precision: nil
    t.index ["context"], name: "index_taggings_on_context"
    t.index ["tag_id", "taggable_id", "taggable_type", "context", "tagger_id", "tagger_type"], name: "taggings_idx", unique: true
    t.index ["tag_id"], name: "index_taggings_on_tag_id"
    t.index ["taggable_id", "taggable_type", "context"], name: "index_taggings_on_taggable_id_and_taggable_type_and_context"
    t.index ["taggable_id", "taggable_type", "tagger_id", "context"], name: "taggings_idy"
    t.index ["taggable_id"], name: "index_taggings_on_taggable_id"
    t.index ["taggable_type"], name: "index_taggings_on_taggable_type"
    t.index ["tagger_id", "tagger_type"], name: "index_taggings_on_tagger_id_and_tagger_type"
    t.index ["tagger_id"], name: "index_taggings_on_tagger_id"
  end

  create_table "tags", id: :serial, force: :cascade do |t|
    t.string "name"
    t.integer "taggings_count", default: 0
    t.index "lower((name)::text) gin_trgm_ops", name: "tags_name_trgm_idx", using: :gin
    t.index ["name"], name: "index_tags_on_name", unique: true
  end

  create_table "team_members", force: :cascade do |t|
    t.bigint "team_id", null: false
    t.bigint "user_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["team_id", "user_id"], name: "index_team_members_on_team_id_and_user_id", unique: true
    t.index ["team_id"], name: "index_team_members_on_team_id"
    t.index ["user_id"], name: "index_team_members_on_user_id"
  end

  create_table "teams", force: :cascade do |t|
    t.string "name", null: false
    t.text "description"
    t.boolean "allow_auto_assign", default: true
    t.bigint "account_id", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "icon", default: ""
    t.string "icon_color", default: ""
    t.index ["account_id"], name: "index_teams_on_account_id"
    t.index ["name", "account_id"], name: "index_teams_on_name_and_account_id", unique: true
  end

  create_table "user_sessions", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "client_id", null: false
    t.string "ip_address"
    t.string "user_agent"
    t.string "browser_name"
    t.string "browser_version"
    t.string "device_name"
    t.string "platform_name"
    t.string "platform_version"
    t.string "city"
    t.string "country"
    t.string "country_code"
    t.datetime "last_activity_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id", "client_id"], name: "index_user_sessions_on_user_id_and_client_id", unique: true
    t.index ["user_id"], name: "index_user_sessions_on_user_id"
  end

  create_table "users", id: :serial, force: :cascade do |t|
    t.string "provider", default: "email", null: false
    t.string "uid", default: "", null: false
    t.string "encrypted_password", default: "", null: false
    t.string "reset_password_token"
    t.datetime "reset_password_sent_at", precision: nil
    t.datetime "remember_created_at", precision: nil
    t.integer "sign_in_count", default: 0, null: false
    t.datetime "current_sign_in_at", precision: nil
    t.datetime "last_sign_in_at", precision: nil
    t.string "current_sign_in_ip"
    t.string "last_sign_in_ip"
    t.string "confirmation_token"
    t.datetime "confirmed_at", precision: nil
    t.datetime "confirmation_sent_at", precision: nil
    t.string "unconfirmed_email"
    t.string "name", null: false
    t.string "display_name"
    t.string "email"
    t.json "tokens"
    t.datetime "created_at", precision: nil, null: false
    t.datetime "updated_at", precision: nil, null: false
    t.string "pubsub_token"
    t.integer "availability", default: 0
    t.jsonb "ui_settings", default: {}
    t.jsonb "custom_attributes", default: {}
    t.string "type"
    t.text "message_signature"
    t.string "otp_secret"
    t.integer "consumed_timestep"
    t.boolean "otp_required_for_login", default: false, null: false
    t.text "otp_backup_codes"
    t.integer "device_trust_version", default: 0, null: false
    t.index ["email"], name: "index_users_on_email"
    t.index ["otp_required_for_login"], name: "index_users_on_otp_required_for_login"
    t.index ["otp_secret"], name: "index_users_on_otp_secret", unique: true
    t.index ["pubsub_token"], name: "index_users_on_pubsub_token", unique: true
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
    t.index ["uid", "provider"], name: "index_users_on_uid_and_provider", unique: true
  end

  create_table "waha_conexoes", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "inbox_id", null: false
    t.datetime "conectada_em"
    t.datetime "caiu_em"
    t.datetime "confirmada_em"
    t.datetime "avisada_em"
    t.datetime "lembrada_em"
    t.datetime "voltou_em"
    t.datetime "conector_desligado_em"
    t.bigint "reconectada_por_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "motivo"
    t.datetime "motivo_ate"
    t.string "motivo_causa"
    t.datetime "outro_numero_em"
    t.index ["account_id"], name: "index_waha_conexoes_on_account_id"
    t.index ["inbox_id", "caiu_em"], name: "index_waha_conexoes_on_inbox_id_and_caiu_em"
    t.index ["inbox_id"], name: "index_waha_conexoes_on_inbox_id_aberta", unique: true, where: "(voltou_em IS NULL)"
    t.index ["reconectada_por_id"], name: "index_waha_conexoes_on_reconectada_por_id", where: "(reconectada_por_id IS NOT NULL)"
  end

  create_table "waha_trazidas", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "inbox_id", null: false
    t.bigint "user_id"
    t.integer "situacao", default: 0, null: false
    t.datetime "periodo_inicio", null: false
    t.datetime "periodo_fim", null: false
    t.boolean "com_grupos", default: false, null: false
    t.datetime "comecar_em", null: false
    t.datetime "comecou_em"
    t.datetime "ultimo_sinal_em"
    t.datetime "terminou_em"
    t.datetime "chegou_em"
    t.text "chegou_id"
    t.integer "trazidas", default: 0, null: false
    t.integer "ja_existiam", default: 0, null: false
    t.integer "falharam", default: 0, null: false
    t.integer "sem_arquivo", default: 0, null: false
    t.integer "sem_resposta", default: 0, null: false
    t.string "desfecho"
    t.string "erro"
    t.jsonb "conversas", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id"], name: "index_waha_trazidas_on_account_id"
    t.index ["inbox_id"], name: "index_waha_trazidas_on_inbox_id"
    t.index ["inbox_id"], name: "index_waha_trazidas_on_inbox_id_ativa", unique: true, where: "(situacao = ANY (ARRAY[0, 1]))"
    t.index ["situacao"], name: "index_waha_trazidas_uma_por_vez", unique: true, where: "(situacao = 1)"
    t.index ["user_id"], name: "index_waha_trazidas_on_user_id", where: "(user_id IS NOT NULL)"
  end

  create_table "webhooks", force: :cascade do |t|
    t.integer "account_id"
    t.integer "inbox_id"
    t.text "url"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "webhook_type", default: 0
    t.jsonb "subscriptions", default: ["conversation_status_changed", "conversation_updated", "conversation_created", "contact_created", "contact_updated", "message_created", "message_updated", "webwidget_triggered"]
    t.string "name"
    t.string "secret"
    t.boolean "include_contact_pii", default: false, null: false
    t.index ["account_id", "url"], name: "index_webhooks_on_account_id_and_url", unique: true
  end

  create_table "whatsapp_api_campaign_recipients", force: :cascade do |t|
    t.bigint "whatsapp_api_campaign_id", null: false
    t.bigint "account_id", null: false
    t.bigint "inbox_id"
    t.bigint "contact_id", null: false
    t.bigint "conversation_id"
    t.bigint "message_id"
    t.integer "status", default: 0, null: false
    t.integer "attempts", default: 0, null: false
    t.string "phone_mask"
    t.string "phone_hash"
    t.string "rendered_body_sha256"
    t.string "provider_message_id"
    t.text "last_error_message"
    t.datetime "started_at"
    t.datetime "sent_at"
    t.datetime "failed_at"
    t.datetime "cancelled_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "adiado_ate"
    t.index ["account_id"], name: "index_whatsapp_api_campaign_recipients_on_account_id"
    t.index ["adiado_ate"], name: "idx_whatsapp_api_campaign_recipients_adiado_ate", where: "(adiado_ate IS NOT NULL)"
    t.index ["contact_id"], name: "index_whatsapp_api_campaign_recipients_on_contact_id"
    t.index ["conversation_id"], name: "index_whatsapp_api_campaign_recipients_on_conversation_id"
    t.index ["inbox_id", "status", "created_at"], name: "idx_wa_api_recipients_inbox_status"
    t.index ["inbox_id"], name: "index_whatsapp_api_campaign_recipients_on_inbox_id"
    t.index ["message_id"], name: "index_whatsapp_api_campaign_recipients_on_message_id"
    t.index ["whatsapp_api_campaign_id", "contact_id"], name: "idx_wa_api_recipients_campaign_contact", unique: true
    t.index ["whatsapp_api_campaign_id", "message_id"], name: "idx_wa_api_recipients_campaign_message", unique: true, where: "(message_id IS NOT NULL)"
    t.index ["whatsapp_api_campaign_id", "phone_hash"], name: "idx_wa_api_recipients_active_phone_hash", unique: true, where: "((phone_hash IS NOT NULL) AND (status = ANY (ARRAY[0, 1, 2])))"
    t.index ["whatsapp_api_campaign_id", "status"], name: "idx_wa_api_recipients_campaign_status"
    t.index ["whatsapp_api_campaign_id"], name: "idx_wa_api_recipients_campaign_id"
  end

  create_table "whatsapp_api_campaigns", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "inbox_id"
    t.bigint "created_by_id"
    t.bigint "whatsapp_api_message_template_id"
    t.string "title", null: false
    t.integer "status", default: 0, null: false
    t.jsonb "audience", default: [], null: false
    t.text "message_body"
    t.jsonb "template_snapshot", default: {}, null: false
    t.jsonb "media_snapshot", default: {}, null: false
    t.integer "recipients_count", default: 0, null: false
    t.integer "sent_count", default: 0, null: false
    t.integer "failed_count", default: 0, null: false
    t.integer "cancelled_count", default: 0, null: false
    t.text "last_error_message"
    t.datetime "scheduled_at"
    t.datetime "started_at"
    t.datetime "paused_at"
    t.datetime "resumed_at"
    t.datetime "completed_at"
    t.datetime "cancelled_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "status", "scheduled_at"], name: "idx_whatsapp_api_campaigns_account_status"
    t.index ["account_id"], name: "index_whatsapp_api_campaigns_on_account_id"
    t.index ["created_by_id"], name: "index_whatsapp_api_campaigns_on_created_by_id"
    t.index ["inbox_id", "status", "scheduled_at"], name: "idx_whatsapp_api_campaigns_inbox_status"
    t.index ["inbox_id"], name: "index_whatsapp_api_campaigns_on_inbox_id"
    t.index ["whatsapp_api_message_template_id"], name: "idx_whatsapp_api_campaigns_template_id"
  end

  create_table "whatsapp_api_message_templates", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "inbox_id"
    t.bigint "created_by_id"
    t.bigint "updated_by_id"
    t.string "name", null: false
    t.text "body", null: false
    t.jsonb "variables", default: [], null: false
    t.datetime "archived_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "inbox_id", "archived_at"], name: "idx_whatsapp_api_templates_inbox"
    t.index ["account_id", "inbox_id", "name"], name: "idx_whatsapp_api_templates_active_name", unique: true, where: "(archived_at IS NULL)"
    t.index ["account_id"], name: "index_whatsapp_api_message_templates_on_account_id"
    t.index ["created_by_id"], name: "index_whatsapp_api_message_templates_on_created_by_id"
    t.index ["inbox_id"], name: "index_whatsapp_api_message_templates_on_inbox_id"
    t.index ["updated_by_id"], name: "index_whatsapp_api_message_templates_on_updated_by_id"
  end

  create_table "whatsapp_hybrid_connections", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "inbox_id", null: false
    t.string "session_name", null: false
    t.string "status", default: "pending", null: false
    t.string "connected_phone"
    t.datetime "risk_accepted_at"
    t.bigint "risk_accepted_by_id"
    t.string "risk_accepted_ip"
    t.boolean "routing_enabled", default: true, null: false
    t.jsonb "disabled_origins", default: [], null: false
    t.integer "rate_limit_per_minute", default: 20, null: false
    t.datetime "status_checked_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "public_id", null: false
    t.text "webhook_secret"
    t.datetime "down_alerted_at"
    t.datetime "paused_at"
    t.index ["account_id"], name: "index_whatsapp_hybrid_connections_on_account_id"
    t.index ["inbox_id"], name: "index_whatsapp_hybrid_connections_on_inbox_id", unique: true
    t.index ["public_id"], name: "index_whatsapp_hybrid_connections_on_public_id", unique: true
    t.index ["session_name"], name: "index_whatsapp_hybrid_connections_on_session_name", unique: true
  end

  create_table "whatsapp_out_of_window_sends", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "inbox_id", null: false
    t.bigint "message_id"
    t.bigint "crm_follow_up_id"
    t.bigint "whatsapp_template_consent_id"
    t.string "tipo", null: false
    t.string "caminho", null: false
    t.string "escolha"
    t.string "template_name", null: false
    t.string "template_language", null: false
    t.string "categoria", null: false
    t.string "origem", null: false
    t.string "motivo"
    t.datetime "created_at", null: false
    t.index ["account_id", "created_at"], name: "idx_whatsapp_oow_sends_account_created"
    t.index ["crm_follow_up_id"], name: "index_whatsapp_out_of_window_sends_on_crm_follow_up_id"
    t.index ["inbox_id", "tipo"], name: "idx_whatsapp_oow_sends_inbox_tipo"
    t.index ["message_id"], name: "index_whatsapp_out_of_window_sends_on_message_id", unique: true
    t.index ["whatsapp_template_consent_id"], name: "idx_whatsapp_oow_sends_consent"
  end

  create_table "whatsapp_proxy_assignments", force: :cascade do |t|
    t.string "session_name", null: false
    t.bigint "account_id", null: false
    t.string "pool", null: false
    t.string "webshare_proxy_id"
    t.string "proxy_address"
    t.integer "proxy_port"
    t.datetime "assigned_at", null: false
    t.string "credential_digest"
    t.string "origin", default: "assigned", null: false
    t.string "previous_proxy_address"
    t.integer "previous_proxy_port"
    t.string "previous_webshare_proxy_id"
    t.string "previous_credential_digest"
    t.string "previous_pool"
    t.bigint "previous_account_id"
    t.string "previous_origin"
    t.integer "apply_failures", default: 0, null: false
    t.datetime "last_apply_failed_at"
    t.datetime "apply_scheduled_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "pool"], name: "index_whatsapp_proxy_assignments_on_account_id_and_pool"
    t.index ["proxy_address"], name: "index_whatsapp_proxy_assignments_on_proxy_address"
    t.index ["session_name"], name: "index_whatsapp_proxy_assignments_on_session_name", unique: true
  end

  create_table "whatsapp_proxy_quarantines", force: :cascade do |t|
    t.string "proxy_address", null: false
    t.string "pool", null: false
    t.datetime "quarantined_until", null: false
    t.string "reason", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["proxy_address"], name: "index_whatsapp_proxy_quarantines_on_proxy_address", unique: true
  end

  create_table "whatsapp_template_consents", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "user_id"
    t.string "marca", null: false
    t.string "acao", null: false
    t.string "versao_aviso", null: false
    t.text "texto_aviso", null: false
    t.jsonb "precos", default: {}, null: false
    t.datetime "created_at", null: false
    t.string "user_name"
    t.index ["account_id", "created_at"], name: "idx_whatsapp_template_consents_account_created"
    t.index ["account_id", "marca", "created_at"], name: "idx_whatsapp_template_consents_account_marca_created"
    t.index ["user_id"], name: "index_whatsapp_template_consents_on_user_id"
  end

  create_table "whatsapp_template_profiles", force: :cascade do |t|
    t.bigint "account_id", null: false
    t.bigint "inbox_id", null: false
    t.string "waba_id", null: false
    t.string "meta_template_id"
    t.string "name", null: false
    t.string "language", null: false
    t.string "friendly_name"
    t.jsonb "fields", default: {}, null: false
    t.jsonb "header_media", default: {}, null: false
    t.string "system_owner"
    t.bigint "created_by_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["account_id", "waba_id"], name: "idx_whatsapp_template_profiles_waba"
    t.index ["created_by_id"], name: "index_whatsapp_template_profiles_on_created_by_id"
    t.index ["inbox_id", "name", "language"], name: "idx_whatsapp_template_profiles_unique", unique: true
  end

  create_table "working_hours", force: :cascade do |t|
    t.bigint "inbox_id"
    t.bigint "account_id"
    t.integer "day_of_week", null: false
    t.boolean "closed_all_day", default: false
    t.integer "open_hour"
    t.integer "open_minutes"
    t.integer "close_hour"
    t.integer "close_minutes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.boolean "open_all_day", default: false
    t.index ["account_id"], name: "index_working_hours_on_account_id"
    t.index ["inbox_id"], name: "index_working_hours_on_inbox_id"
  end

  add_foreign_key "account_email_oauth_apps", "accounts"
  add_foreign_key "account_users", "custom_roles"
  add_foreign_key "active_storage_attachments", "active_storage_blobs", column: "blob_id"
  add_foreign_key "active_storage_variant_records", "active_storage_blobs", column: "blob_id"
  add_foreign_key "autonomia_account_links", "accounts", on_delete: :cascade
  add_foreign_key "autonomia_acessos_da_seguradora", "accounts"
  add_foreign_key "autonomia_acessos_da_seguradora", "autonomia_agents", on_delete: :cascade
  add_foreign_key "autonomia_agent_build_threads", "accounts"
  add_foreign_key "autonomia_agent_build_threads", "autonomia_agents"
  add_foreign_key "autonomia_agent_build_threads", "users", column: "created_by_id"
  add_foreign_key "autonomia_agent_events", "accounts"
  add_foreign_key "autonomia_agent_events", "autonomia_agents"
  add_foreign_key "autonomia_agent_faq_suggestions", "accounts"
  add_foreign_key "autonomia_agent_faq_suggestions", "autonomia_agents", on_delete: :cascade
  add_foreign_key "autonomia_agent_inboxes", "accounts"
  add_foreign_key "autonomia_agent_inboxes", "agent_bots"
  add_foreign_key "autonomia_agent_inboxes", "autonomia_agents"
  add_foreign_key "autonomia_agent_inboxes", "inboxes", on_delete: :nullify
  add_foreign_key "autonomia_agent_instruction_versions", "accounts"
  add_foreign_key "autonomia_agent_instruction_versions", "autonomia_agents", on_delete: :cascade
  add_foreign_key "autonomia_agent_instruction_versions", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "autonomia_agent_knowledge", "accounts"
  add_foreign_key "autonomia_agent_knowledge", "autonomia_agents"
  add_foreign_key "autonomia_agent_sources", "accounts"
  add_foreign_key "autonomia_agent_sources", "autonomia_agents"
  add_foreign_key "autonomia_agent_sources", "crm_meta_ads_comment_cares", column: "care_id", on_delete: :cascade, validate: false
  add_foreign_key "autonomia_agent_specialists", "accounts"
  add_foreign_key "autonomia_agent_specialists", "autonomia_agents", column: "delegate_agent_id", on_delete: :cascade
  add_foreign_key "autonomia_agent_tool_runs", "accounts"
  add_foreign_key "autonomia_agent_tools", "accounts"
  add_foreign_key "autonomia_agent_tools", "autonomia_agents", on_delete: :cascade
  add_foreign_key "autonomia_agent_voice_versions", "accounts", on_delete: :cascade
  add_foreign_key "autonomia_agent_voice_versions", "autonomia_agents", on_delete: :cascade
  add_foreign_key "autonomia_agents", "accounts"
  add_foreign_key "autonomia_agents", "users", column: "created_by_id"
  add_foreign_key "autonomia_agents", "users", column: "deleted_by_id", on_delete: :nullify
  add_foreign_key "autonomia_automacao_campanhas_da_vez", "accounts"
  add_foreign_key "autonomia_automacao_campanhas_da_vez", "autonomia_automacoes", column: "automacao_id"
  add_foreign_key "autonomia_automacao_conversoes", "accounts"
  add_foreign_key "autonomia_automacao_conversoes", "autonomia_automacoes", column: "definicao_id"
  add_foreign_key "autonomia_automacao_execucoes", "accounts"
  add_foreign_key "autonomia_automacao_execucoes", "autonomia_automacao_versoes", column: "versao_id"
  add_foreign_key "autonomia_automacao_execucoes", "autonomia_automacoes", column: "automacao_id"
  add_foreign_key "autonomia_automacao_registros", "accounts"
  add_foreign_key "autonomia_automacao_registros", "autonomia_automacao_execucoes", column: "execucao_id"
  add_foreign_key "autonomia_automacao_registros", "autonomia_automacoes", column: "automacao_id"
  add_foreign_key "autonomia_automacao_versoes", "accounts"
  add_foreign_key "autonomia_automacao_versoes", "autonomia_automacoes", column: "automacao_id"
  add_foreign_key "autonomia_automacao_versoes", "users", column: "autor_id", on_delete: :nullify
  add_foreign_key "autonomia_automacao_versoes_envios", "accounts", on_delete: :cascade
  add_foreign_key "autonomia_automacao_versoes_envios", "autonomia_automacao_execucoes", column: "execucao_id", on_delete: :nullify
  add_foreign_key "autonomia_automacao_versoes_envios", "autonomia_automacoes", column: "automacao_id", on_delete: :cascade
  add_foreign_key "autonomia_automacao_versoes_envios", "contacts", on_delete: :cascade
  add_foreign_key "autonomia_automacao_versoes_vencedoras", "accounts", on_delete: :cascade
  add_foreign_key "autonomia_automacao_versoes_vencedoras", "autonomia_automacoes", column: "automacao_id", on_delete: :cascade
  add_foreign_key "autonomia_automacao_versoes_vencedoras", "users", column: "escolhida_por_user_id", on_delete: :nullify
  add_foreign_key "autonomia_automacoes", "accounts"
  add_foreign_key "autonomia_automacoes", "autonomia_automacao_versoes", column: "versao_ativa_id", on_delete: :nullify
  add_foreign_key "autonomia_automacoes", "users", column: "ligada_por_id", on_delete: :nullify
  add_foreign_key "autonomia_cotacoes_de_auto", "accounts"
  add_foreign_key "autonomia_cotacoes_de_auto", "autonomia_agents", on_delete: :cascade
  add_foreign_key "autonomia_cotacoes_de_auto", "conversations", on_delete: :cascade
  add_foreign_key "autonomia_cotacoes_de_garantia", "accounts"
  add_foreign_key "autonomia_cotacoes_de_garantia", "autonomia_agents", on_delete: :cascade
  add_foreign_key "autonomia_cotacoes_de_garantia", "conversations", on_delete: :cascade
  add_foreign_key "autonomia_cotacoes_de_viagem", "accounts"
  add_foreign_key "autonomia_cotacoes_de_viagem", "autonomia_agents", on_delete: :cascade
  add_foreign_key "autonomia_cotacoes_de_viagem", "conversations", on_delete: :cascade
  add_foreign_key "autonomia_decisor_decisoes", "accounts", on_delete: :cascade
  add_foreign_key "autonomia_decisor_decisoes", "automation_rules", on_delete: :nullify
  add_foreign_key "autonomia_decisor_decisoes", "autonomia_decisores", column: "decisor_id", on_delete: :cascade
  add_foreign_key "autonomia_decisor_decisoes", "conversations", on_delete: :cascade
  add_foreign_key "autonomia_decisor_decisoes", "crm_cards", on_delete: :cascade
  add_foreign_key "autonomia_decisor_decisoes", "messages", on_delete: :cascade
  add_foreign_key "autonomia_decisor_decisoes", "users", column: "resolvida_por_id", on_delete: :nullify
  add_foreign_key "autonomia_decisores", "accounts", on_delete: :cascade
  add_foreign_key "autonomia_desempenho_fichas", "accounts", on_delete: :cascade
  add_foreign_key "autonomia_desempenho_leituras", "accounts", on_delete: :cascade
  add_foreign_key "autonomia_desempenho_leituras", "conversations", on_delete: :cascade
  add_foreign_key "autonomia_desempenho_procuras", "accounts", on_delete: :cascade
  add_foreign_key "autonomia_desempenho_procuras", "conversations", on_delete: :cascade
  add_foreign_key "autonomia_desempenho_recomendacoes", "accounts", on_delete: :cascade
  add_foreign_key "autonomia_desempenho_rodadas", "accounts", on_delete: :cascade
  add_foreign_key "autonomia_emissoes_de_garantia", "accounts"
  add_foreign_key "autonomia_emissoes_de_garantia", "autonomia_cotacoes_de_garantia", column: "cotacao_id", on_delete: :nullify
  add_foreign_key "autonomia_emissoes_de_garantia", "conversations", on_delete: :nullify
  add_foreign_key "autonomia_ferramentas_premium_consultas", "accounts", on_delete: :cascade
  add_foreign_key "autonomia_ferramentas_premium_saldos", "accounts", on_delete: :cascade
  add_foreign_key "autonomia_ferramentas_prontas_acessos", "accounts", on_delete: :cascade
  add_foreign_key "autonomia_ferramentas_prontas_usos", "accounts", on_delete: :cascade
  add_foreign_key "autonomia_guide_avisos", "accounts", on_delete: :cascade
  add_foreign_key "autonomia_guide_avisos", "autonomia_guide_turns", column: "turno_id", on_delete: :nullify
  add_foreign_key "autonomia_guide_avisos", "users", on_delete: :cascade
  add_foreign_key "autonomia_guide_changes", "autonomia_guide_executions", column: "execution_id", on_delete: :cascade
  add_foreign_key "autonomia_guide_conversations", "accounts", on_delete: :cascade
  add_foreign_key "autonomia_guide_conversations", "users", on_delete: :cascade
  add_foreign_key "autonomia_guide_executions", "accounts", on_delete: :cascade
  add_foreign_key "autonomia_guide_executions", "autonomia_guide_tasks", column: "task_id", on_delete: :nullify
  add_foreign_key "autonomia_guide_executions", "users", column: "desfeita_por_id", on_delete: :nullify
  add_foreign_key "autonomia_guide_executions", "users", on_delete: :cascade
  add_foreign_key "autonomia_guide_memorias", "accounts", on_delete: :cascade
  add_foreign_key "autonomia_guide_memorias", "autonomia_guide_turns", column: "turno_id", on_delete: :nullify
  add_foreign_key "autonomia_guide_memorias", "users", on_delete: :cascade
  add_foreign_key "autonomia_guide_reviews", "accounts", on_delete: :cascade
  add_foreign_key "autonomia_guide_reviews", "autonomia_guide_turns", column: "turno_id", on_delete: :nullify
  add_foreign_key "autonomia_guide_reviews", "users", on_delete: :cascade
  add_foreign_key "autonomia_guide_task_items", "autonomia_guide_tasks", column: "task_id", on_delete: :cascade
  add_foreign_key "autonomia_guide_tasks", "accounts", on_delete: :cascade
  add_foreign_key "autonomia_guide_tasks", "autonomia_guide_turns", column: "turno_id", on_delete: :nullify
  add_foreign_key "autonomia_guide_tasks", "users", on_delete: :cascade
  add_foreign_key "autonomia_guide_turns", "autonomia_guide_conversations", column: "conversation_id", on_delete: :cascade
  add_foreign_key "autonomia_guide_turns", "autonomia_guide_executions", column: "execution_id", on_delete: :nullify
  add_foreign_key "autonomia_guide_vigias", "accounts", on_delete: :cascade
  add_foreign_key "autonomia_guide_vigias", "users", column: "criado_por_id", on_delete: :nullify
  add_foreign_key "autonomia_guide_voice_sessions", "accounts", on_delete: :cascade
  add_foreign_key "autonomia_guide_voice_sessions", "autonomia_guide_conversations", column: "conversation_id", on_delete: :nullify
  add_foreign_key "autonomia_guide_voice_sessions", "users", on_delete: :cascade
  add_foreign_key "autonomia_insurance_connections", "accounts"
  add_foreign_key "autonomia_planos_de_agente", "accounts", on_delete: :cascade
  add_foreign_key "autonomia_prontas_proxies", "accounts", on_delete: :cascade
  add_foreign_key "autonomia_prospecting_leads", "accounts", on_delete: :cascade
  add_foreign_key "autonomia_prospecting_leads", "autonomia_prospecting_company_profiles", column: "company_profile_id", on_delete: :nullify
  add_foreign_key "autonomia_prospecting_leads", "autonomia_prospecting_searches", column: "prospect_search_id", on_delete: :nullify
  add_foreign_key "autonomia_prospecting_leads", "contacts", on_delete: :nullify
  add_foreign_key "autonomia_prospecting_leads", "crm_cards", on_delete: :nullify
  add_foreign_key "autonomia_prospecting_leads", "users", column: "consent_refused_by_id", on_delete: :nullify
  add_foreign_key "autonomia_prospecting_list_leads", "accounts", on_delete: :cascade
  add_foreign_key "autonomia_prospecting_list_leads", "autonomia_prospecting_leads", column: "prospect_lead_id", on_delete: :cascade
  add_foreign_key "autonomia_prospecting_list_leads", "autonomia_prospecting_lists", column: "prospect_list_id", on_delete: :cascade
  add_foreign_key "autonomia_prospecting_lists", "accounts", on_delete: :cascade
  add_foreign_key "autonomia_prospecting_lists", "users", on_delete: :nullify
  add_foreign_key "autonomia_prospecting_saved_presets", "accounts", on_delete: :cascade
  add_foreign_key "autonomia_prospecting_saved_presets", "users", on_delete: :nullify
  add_foreign_key "autonomia_prospecting_scoring_profile_accounts", "accounts", on_delete: :cascade
  add_foreign_key "autonomia_prospecting_scoring_profile_accounts", "autonomia_prospecting_scoring_profiles", column: "scoring_profile_id", on_delete: :cascade
  add_foreign_key "autonomia_prospecting_scoring_profiles", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "autonomia_prospecting_scoring_profiles", "users", column: "updated_by_id", on_delete: :nullify
  add_foreign_key "autonomia_prospecting_searches", "accounts", on_delete: :cascade
  add_foreign_key "autonomia_prospecting_searches", "users", on_delete: :nullify
  add_foreign_key "autonomia_prospecting_settings", "accounts", on_delete: :cascade
  add_foreign_key "autonomia_prospecting_settings", "autonomia_prospecting_scoring_profiles", column: "scoring_profile_id", on_delete: :nullify
  add_foreign_key "autonomia_prospecting_settings", "crm_pipeline_stages", column: "default_crm_stage_id", on_delete: :nullify
  add_foreign_key "autonomia_prospecting_settings", "crm_pipelines", column: "default_crm_pipeline_id", on_delete: :nullify
  add_foreign_key "autonomia_user_links", "users", on_delete: :cascade
  add_foreign_key "brand_import_jobs", "accounts", on_delete: :cascade
  add_foreign_key "brand_import_jobs", "users", on_delete: :nullify
  add_foreign_key "brand_kits", "accounts", on_delete: :cascade
  add_foreign_key "brand_kits", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "campaign_audience_links", "accounts", on_delete: :cascade
  add_foreign_key "campaign_audience_links", "campaign_imports", on_delete: :nullify
  add_foreign_key "campaign_control_contacts", "accounts", on_delete: :cascade
  add_foreign_key "campaign_control_contacts", "campaign_audience_links", on_delete: :cascade
  add_foreign_key "campaign_control_contacts", "contacts", on_delete: :cascade
  add_foreign_key "campaign_free_text_deliveries", "accounts", on_delete: :cascade
  add_foreign_key "campaign_free_text_deliveries", "campaigns", on_delete: :cascade
  add_foreign_key "campaign_free_texts", "accounts", on_delete: :cascade
  add_foreign_key "campaign_free_texts", "campaigns", on_delete: :cascade
  add_foreign_key "campaign_journey_drafts", "accounts", on_delete: :cascade
  add_foreign_key "campaign_journey_drafts", "email_campaigns", on_delete: :cascade
  add_foreign_key "campaign_journey_drafts", "users", on_delete: :nullify
  add_foreign_key "campaign_pauses", "accounts", on_delete: :cascade
  add_foreign_key "campaign_pauses", "users", column: "paused_by_id", on_delete: :nullify
  add_foreign_key "campaign_pauses", "users", column: "resumed_by_id", on_delete: :nullify
  add_foreign_key "campaign_recipients", "accounts", on_delete: :cascade
  add_foreign_key "campaign_recipients", "campaigns", on_delete: :cascade
  add_foreign_key "campaign_recipients", "contacts", on_delete: :cascade
  add_foreign_key "campaign_recipients", "inboxes", on_delete: :cascade
  add_foreign_key "campaign_reply_codes", "accounts", on_delete: :cascade
  add_foreign_key "campaign_version_contacts", "accounts", on_delete: :cascade
  add_foreign_key "campaign_version_contacts", "campaign_audience_links", on_delete: :cascade
  add_foreign_key "campaign_version_contacts", "contacts", on_delete: :cascade
  add_foreign_key "campanha_opcoes_de_envio", "accounts"
  add_foreign_key "carteira_apolice_eventos", "campaign_imports", on_delete: :nullify
  add_foreign_key "carteira_apolice_eventos", "carteira_apolices", column: "apolice_id", on_delete: :cascade
  add_foreign_key "carteira_apolice_eventos", "users", on_delete: :nullify
  add_foreign_key "carteira_apolices", "accounts"
  add_foreign_key "carteira_apolices", "campaign_imports", on_delete: :nullify
  add_foreign_key "carteira_apolices", "carteira_apolices", column: "apolice_anterior_id", on_delete: :nullify
  add_foreign_key "carteira_apolices", "carteira_leituras", column: "leitura_id", on_delete: :nullify
  add_foreign_key "carteira_apolices", "companies", on_delete: :nullify
  add_foreign_key "carteira_apolices", "contacts"
  add_foreign_key "carteira_apolices", "crm_cards", on_delete: :nullify
  add_foreign_key "carteira_confirmacoes", "accounts"
  add_foreign_key "carteira_confirmacoes", "contact_inboxes", on_delete: :cascade
  add_foreign_key "carteira_leitura_itens", "accounts"
  add_foreign_key "carteira_leitura_itens", "carteira_apolices", column: "apolice_id", on_delete: :nullify
  add_foreign_key "carteira_leitura_itens", "carteira_leituras", column: "leitura_id", on_delete: :cascade
  add_foreign_key "carteira_leitura_itens", "contacts", on_delete: :nullify
  add_foreign_key "carteira_leituras", "accounts"
  add_foreign_key "carteira_leituras", "users", on_delete: :nullify
  add_foreign_key "carteira_links_dos_seguros", "accounts"
  add_foreign_key "carteira_links_dos_seguros", "contacts", on_delete: :cascade
  add_foreign_key "carteira_links_dos_seguros", "inboxes", on_delete: :nullify
  add_foreign_key "carteira_links_dos_seguros", "users", on_delete: :nullify
  add_foreign_key "carteira_renovacao_configs", "accounts"
  add_foreign_key "carteira_renovacao_configs", "crm_pipeline_stages", column: "stage_id", on_delete: :nullify
  add_foreign_key "carteira_renovacao_configs", "crm_pipelines", column: "pipeline_id", on_delete: :nullify
  add_foreign_key "carteira_renovacao_configs", "inboxes", column: "aviso_inbox_id", on_delete: :nullify
  add_foreign_key "carteira_renovacao_configs", "inboxes", on_delete: :nullify
  add_foreign_key "carteira_renovacao_configs", "users", on_delete: :nullify
  add_foreign_key "contacts", "users", column: "opted_out_by_id", on_delete: :nullify, validate: false
  add_foreign_key "conversa_canal_email_lido_caixas", "accounts", on_delete: :cascade
  add_foreign_key "conversa_canal_email_lido_caixas", "inboxes", on_delete: :cascade
  add_foreign_key "conversa_canal_email_lidos", "accounts", on_delete: :cascade
  add_foreign_key "conversa_canal_email_lidos", "inboxes", on_delete: :cascade
  add_foreign_key "conversa_canal_email_lidos", "messages", on_delete: :cascade
  add_foreign_key "conversa_canal_pastas_do_email", "conversations", on_delete: :cascade
  add_foreign_key "conversa_canal_remetentes_no_spam", "accounts", on_delete: :cascade
  add_foreign_key "conversa_canal_remetentes_no_spam", "inboxes", on_delete: :cascade
  add_foreign_key "conversas_fixadas", "accounts", on_delete: :cascade
  add_foreign_key "conversas_fixadas", "conversations", on_delete: :cascade
  add_foreign_key "conversas_fixadas", "users", on_delete: :cascade
  add_foreign_key "conversation_audience_batches", "conversation_audience_searches", column: "search_id", on_delete: :cascade
  add_foreign_key "conversation_audience_people", "contacts", on_delete: :cascade
  add_foreign_key "conversation_audience_people", "conversation_audience_searches", column: "search_id", on_delete: :cascade
  add_foreign_key "conversation_audience_people", "conversations", on_delete: :cascade
  add_foreign_key "conversation_audience_searches", "accounts", on_delete: :cascade
  add_foreign_key "conversation_audience_searches", "campaign_imports", on_delete: :nullify
  add_foreign_key "conversation_audience_searches", "users", on_delete: :nullify
  add_foreign_key "conversation_monitor_daily_usages", "accounts", on_delete: :cascade
  add_foreign_key "conversation_monitor_evaluations", "accounts", on_delete: :cascade
  add_foreign_key "conversation_monitor_evaluations", "conversation_monitors", column: "monitor_id", on_delete: :cascade
  add_foreign_key "conversation_monitor_evaluations", "conversations", on_delete: :cascade
  add_foreign_key "conversation_monitor_scans", "conversation_monitors", column: "monitor_id", on_delete: :cascade
  add_foreign_key "conversation_monitor_work_items", "accounts", on_delete: :cascade
  add_foreign_key "conversation_monitor_work_items", "conversations", on_delete: :cascade
  add_foreign_key "conversation_monitors", "accounts", on_delete: :cascade
  add_foreign_key "conversation_monitors", "users", on_delete: :nullify
  add_foreign_key "crm_activities", "accounts"
  add_foreign_key "crm_activities", "conversations", on_delete: :cascade
  add_foreign_key "crm_activities", "crm_cards", column: "card_id", on_delete: :cascade
  add_foreign_key "crm_agent_availabilities", "accounts", on_delete: :cascade
  add_foreign_key "crm_agent_availabilities", "users", on_delete: :cascade
  add_foreign_key "crm_agent_booking_links", "accounts"
  add_foreign_key "crm_agent_booking_links", "crm_agent_booking_profiles", column: "booking_profile_id"
  add_foreign_key "crm_agent_booking_links", "inboxes", on_delete: :nullify
  add_foreign_key "crm_agent_booking_links", "users", column: "agent_id"
  add_foreign_key "crm_agent_booking_profiles", "accounts"
  add_foreign_key "crm_agent_booking_profiles", "crm_pipeline_stages", column: "post_meeting_stage_id", on_delete: :nullify
  add_foreign_key "crm_agent_booking_profiles", "inboxes", column: "notice_inbox_id", on_delete: :nullify
  add_foreign_key "crm_agent_booking_profiles", "inboxes", on_delete: :nullify
  add_foreign_key "crm_ai_stage_suggestions", "accounts"
  add_foreign_key "crm_ai_stage_suggestions", "crm_cards", column: "card_id", on_delete: :cascade
  add_foreign_key "crm_ai_stage_suggestions", "crm_pipeline_stages", column: "from_stage_id"
  add_foreign_key "crm_ai_stage_suggestions", "crm_pipeline_stages", column: "to_stage_id"
  add_foreign_key "crm_booking_account_addresses", "accounts", on_delete: :cascade
  add_foreign_key "crm_booking_invites", "contacts", on_delete: :cascade
  add_foreign_key "crm_booking_invites", "conversations", on_delete: :nullify
  add_foreign_key "crm_booking_invites", "crm_agent_booking_links", column: "booking_link_id", on_delete: :nullify
  add_foreign_key "crm_booking_invites", "crm_agent_booking_profiles", column: "booking_profile_id", on_delete: :cascade
  add_foreign_key "crm_booking_invites", "crm_cards", column: "card_id", on_delete: :nullify
  add_foreign_key "crm_booking_invites", "crm_meetings", column: "meeting_id", on_delete: :nullify
  add_foreign_key "crm_booking_invites", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "crm_booking_notice_stops", "contacts", on_delete: :cascade
  add_foreign_key "crm_calendar_sync_states", "accounts"
  add_foreign_key "crm_calendar_sync_states", "inboxes", on_delete: :nullify
  add_foreign_key "crm_card_conversations", "accounts"
  add_foreign_key "crm_card_conversations", "conversations", on_delete: :cascade
  add_foreign_key "crm_card_conversations", "crm_cards", column: "card_id", on_delete: :cascade
  add_foreign_key "crm_card_conversations", "users", column: "linked_by_id"
  add_foreign_key "crm_cards", "accounts"
  add_foreign_key "crm_cards", "contacts", column: "solicitante_contact_id", on_delete: :nullify
  add_foreign_key "crm_cards", "contacts", on_delete: :cascade
  add_foreign_key "crm_cards", "conversations", on_delete: :cascade
  add_foreign_key "crm_cards", "crm_pipeline_stages", column: "stage_id"
  add_foreign_key "crm_cards", "crm_pipelines", column: "pipeline_id"
  add_foreign_key "crm_cards", "inboxes", on_delete: :nullify
  add_foreign_key "crm_cards", "teams"
  add_foreign_key "crm_cards", "users", column: "owner_id"
  add_foreign_key "crm_follow_up_series", "accounts"
  add_foreign_key "crm_follow_up_series", "companies", on_delete: :cascade
  add_foreign_key "crm_follow_up_series", "contacts", on_delete: :cascade
  add_foreign_key "crm_follow_up_series", "conversations", on_delete: :nullify
  add_foreign_key "crm_follow_up_series", "crm_cards", column: "card_id", on_delete: :cascade
  add_foreign_key "crm_follow_up_series", "teams", column: "recipient_team_id", on_delete: :nullify
  add_foreign_key "crm_follow_up_series", "users", column: "created_by_id"
  add_foreign_key "crm_follow_ups", "accounts"
  add_foreign_key "crm_follow_ups", "companies", on_delete: :cascade
  add_foreign_key "crm_follow_ups", "contacts", on_delete: :cascade
  add_foreign_key "crm_follow_ups", "conversations", on_delete: :cascade
  add_foreign_key "crm_follow_ups", "crm_cards", column: "card_id", on_delete: :cascade
  add_foreign_key "crm_follow_ups", "crm_follow_up_series", column: "series_id", on_delete: :nullify
  add_foreign_key "crm_follow_ups", "inboxes", on_delete: :nullify
  add_foreign_key "crm_follow_ups", "teams", column: "recipient_team_id", on_delete: :nullify
  add_foreign_key "crm_follow_ups", "users", column: "assignee_id"
  add_foreign_key "crm_follow_ups", "users", column: "created_by_id"
  add_foreign_key "crm_google_conversion_events", "accounts", on_delete: :cascade
  add_foreign_key "crm_inbox_agent_accesses", "accounts", on_delete: :cascade
  add_foreign_key "crm_inbox_agent_accesses", "inboxes", on_delete: :cascade
  add_foreign_key "crm_inbox_agent_accesses", "users", on_delete: :cascade
  add_foreign_key "crm_inbox_agent_pipelines", "accounts", on_delete: :cascade
  add_foreign_key "crm_inbox_agent_pipelines", "crm_inbox_agent_accesses", column: "access_id", on_delete: :cascade
  add_foreign_key "crm_inbox_agent_pipelines", "crm_pipelines", column: "pipeline_id", on_delete: :cascade
  add_foreign_key "crm_inbox_ai_agents", "accounts", on_delete: :cascade
  add_foreign_key "crm_inbox_ai_agents", "autonomia_agents", on_delete: :cascade
  add_foreign_key "crm_inbox_ai_agents", "crm_pipelines", column: "pipeline_id", on_delete: :cascade
  add_foreign_key "crm_inbox_ai_agents", "inboxes", on_delete: :cascade
  add_foreign_key "crm_inbox_settings", "accounts"
  add_foreign_key "crm_inbox_settings", "crm_pipeline_stages", column: "default_stage_id"
  add_foreign_key "crm_inbox_settings", "crm_pipelines", column: "default_pipeline_id"
  add_foreign_key "crm_inbox_settings", "inboxes", on_delete: :nullify
  add_foreign_key "crm_integration_tokens", "account_users", on_delete: :nullify
  add_foreign_key "crm_integration_tokens", "accounts"
  add_foreign_key "crm_integration_tokens", "custom_roles", on_delete: :nullify
  add_foreign_key "crm_integration_tokens", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "crm_meeting_guests", "accounts"
  add_foreign_key "crm_meeting_guests", "contacts", on_delete: :cascade
  add_foreign_key "crm_meeting_guests", "crm_meetings", column: "meeting_id"
  add_foreign_key "crm_meeting_guests", "users"
  add_foreign_key "crm_meeting_notices", "crm_meetings", column: "meeting_id", on_delete: :cascade
  add_foreign_key "crm_meetings", "accounts"
  add_foreign_key "crm_meetings", "conversations", on_delete: :nullify
  add_foreign_key "crm_meetings", "crm_cards", column: "card_id", on_delete: :cascade
  add_foreign_key "crm_meetings", "crm_follow_ups", column: "reminder_id", on_delete: :nullify
  add_foreign_key "crm_meetings", "inboxes", on_delete: :nullify
  add_foreign_key "crm_meetings", "users", column: "created_by_id"
  add_foreign_key "crm_memoria_chaves", "accounts", on_delete: :cascade
  add_foreign_key "crm_memoria_fatos", "contacts", on_delete: :cascade
  add_foreign_key "crm_memoria_fatos", "crm_cards", column: "card_id", on_delete: :cascade
  add_foreign_key "crm_meta_ad_frequency_windows", "accounts", on_delete: :cascade
  add_foreign_key "crm_meta_ad_insights_daily", "accounts", on_delete: :cascade
  add_foreign_key "crm_meta_ad_links", "accounts", on_delete: :cascade
  add_foreign_key "crm_meta_ad_links", "conversations", on_delete: :cascade
  add_foreign_key "crm_meta_ad_objects", "accounts", on_delete: :cascade
  add_foreign_key "crm_meta_ad_placements_daily", "accounts", on_delete: :cascade
  add_foreign_key "crm_meta_ads_comment_actions", "accounts"
  add_foreign_key "crm_meta_ads_comment_actions", "conversations", on_delete: :nullify
  add_foreign_key "crm_meta_ads_comment_actions", "users", on_delete: :nullify
  add_foreign_key "crm_meta_ads_comment_cares", "accounts", on_delete: :cascade
  add_foreign_key "crm_meta_ads_comment_cares", "autonomia_agents", column: "agent_id", on_delete: :nullify
  add_foreign_key "crm_meta_ads_comment_cares", "inboxes", on_delete: :cascade
  add_foreign_key "crm_meta_ads_comment_cares", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "crm_meta_ads_comment_drafts", "accounts", on_delete: :cascade
  add_foreign_key "crm_meta_ads_comment_paths", "accounts", on_delete: :cascade
  add_foreign_key "crm_meta_ads_comment_paths", "conversations", on_delete: :nullify
  add_foreign_key "crm_meta_ads_comment_paths", "crm_meta_ads_comment_cares", column: "care_id", on_delete: :cascade
  add_foreign_key "crm_meta_ads_comment_paths", "inboxes", on_delete: :cascade
  add_foreign_key "crm_meta_ads_comment_people", "accounts", on_delete: :cascade
  add_foreign_key "crm_meta_ads_comment_sales", "accounts", on_delete: :cascade
  add_foreign_key "crm_meta_ads_comment_sales", "conversations", on_delete: :cascade
  add_foreign_key "crm_meta_ads_comment_sales", "crm_meta_ads_comment_cares", column: "care_id", on_delete: :cascade
  add_foreign_key "crm_meta_ads_connections", "accounts", on_delete: :cascade
  add_foreign_key "crm_meta_ads_created_objects", "accounts", on_delete: :cascade
  add_foreign_key "crm_meta_ads_lead_forms", "accounts", on_delete: :cascade
  add_foreign_key "crm_meta_ads_lead_forms", "crm_pipeline_stages", column: "brought_stage_id", on_delete: :nullify
  add_foreign_key "crm_meta_ads_lead_forms", "crm_pipeline_stages", column: "stage_id", on_delete: :nullify
  add_foreign_key "crm_meta_ads_lead_forms", "crm_pipelines", column: "brought_pipeline_id", on_delete: :nullify
  add_foreign_key "crm_meta_ads_lead_forms", "crm_pipelines", column: "pipeline_id", on_delete: :nullify
  add_foreign_key "crm_meta_ads_leads", "accounts", on_delete: :cascade
  add_foreign_key "crm_meta_ads_leads", "contacts", on_delete: :nullify
  add_foreign_key "crm_meta_ads_leads", "crm_cards", column: "card_id", on_delete: :nullify
  add_foreign_key "crm_meta_ads_pages", "accounts", on_delete: :cascade
  add_foreign_key "crm_meta_ads_post_readings", "accounts", on_delete: :cascade
  add_foreign_key "crm_meta_ads_post_readings", "users", column: "corrected_by_id", on_delete: :nullify
  add_foreign_key "crm_meta_ads_sale_alerts", "accounts", on_delete: :cascade
  add_foreign_key "crm_meta_ads_sale_alerts", "users", on_delete: :cascade
  add_foreign_key "crm_meta_advisor_actions", "accounts", on_delete: :cascade
  add_foreign_key "crm_meta_advisor_actions", "crm_meta_advisor_runs", column: "last_run_id", on_delete: :nullify
  add_foreign_key "crm_meta_advisor_actions", "crm_meta_advisor_runs", column: "run_id", on_delete: :nullify
  add_foreign_key "crm_meta_advisor_actions", "users", column: "opened_by_id", on_delete: :nullify
  add_foreign_key "crm_meta_advisor_actions", "users", column: "resolved_by_id", on_delete: :nullify
  add_foreign_key "crm_meta_advisor_runs", "accounts", on_delete: :cascade
  add_foreign_key "crm_passagens", "accounts", on_delete: :cascade
  add_foreign_key "crm_passagens", "conversations", on_delete: :cascade
  add_foreign_key "crm_passagens", "crm_cards", column: "card_id", on_delete: :nullify
  add_foreign_key "crm_passagens", "crm_pipelines", column: "pipeline_id", on_delete: :nullify
  add_foreign_key "crm_person_goals", "accounts", on_delete: :cascade
  add_foreign_key "crm_person_goals", "crm_pipelines", column: "pipeline_id", on_delete: :cascade
  add_foreign_key "crm_person_goals", "users", on_delete: :cascade
  add_foreign_key "crm_pipeline_inboxes", "accounts"
  add_foreign_key "crm_pipeline_inboxes", "crm_pipeline_stages", column: "default_stage_id"
  add_foreign_key "crm_pipeline_inboxes", "crm_pipelines", column: "pipeline_id"
  add_foreign_key "crm_pipeline_inboxes", "inboxes", on_delete: :nullify
  add_foreign_key "crm_pipeline_inboxes", "users", column: "created_by_id"
  add_foreign_key "crm_pipeline_stages", "accounts"
  add_foreign_key "crm_pipeline_stages", "crm_pipelines", column: "pipeline_id"
  add_foreign_key "crm_pipelines", "accounts"
  add_foreign_key "crm_pipelines", "users", column: "created_by_id"
  add_foreign_key "crm_saved_views", "accounts"
  add_foreign_key "crm_saved_views", "crm_pipelines", column: "pipeline_id"
  add_foreign_key "crm_saved_views", "users"
  add_foreign_key "crm_stage_automation_executions", "accounts"
  add_foreign_key "crm_stage_automation_executions", "crm_cards", column: "card_id", on_delete: :cascade
  add_foreign_key "crm_stage_automation_executions", "crm_stage_automations", column: "stage_automation_id"
  add_foreign_key "crm_stage_automation_steps", "accounts"
  add_foreign_key "crm_stage_automation_steps", "crm_stage_automations", column: "stage_automation_id"
  add_foreign_key "crm_stage_automations", "accounts"
  add_foreign_key "crm_stage_automations", "crm_pipeline_stages", column: "stage_id"
  add_foreign_key "crm_stage_automations", "crm_pipelines", column: "pipeline_id"
  add_foreign_key "crm_stage_automations", "users", column: "created_by_id"
  add_foreign_key "crm_subject_decisions", "accounts", on_delete: :cascade
  add_foreign_key "crm_subject_decisions", "conversations", on_delete: :cascade
  add_foreign_key "crm_subject_decisions", "crm_cards", column: "card_id", on_delete: :nullify
  add_foreign_key "crm_subject_decisions", "crm_pipelines", column: "pipeline_id", on_delete: :nullify
  add_foreign_key "crm_subject_decisions", "messages", on_delete: :nullify
  add_foreign_key "ctwa_tracked_link_clicks", "accounts", on_delete: :cascade
  add_foreign_key "ctwa_tracked_link_clicks", "conversations", on_delete: :nullify
  add_foreign_key "ctwa_tracked_link_clicks", "ctwa_tracked_links", column: "tracked_link_id", on_delete: :cascade
  add_foreign_key "ctwa_tracked_links", "accounts", on_delete: :cascade
  add_foreign_key "ctwa_tracked_links", "inboxes", on_delete: :cascade
  add_foreign_key "data_exports", "accounts"
  add_foreign_key "data_exports", "users", column: "initiated_by_id", on_delete: :nullify
  add_foreign_key "email_campaign_import_issues", "email_campaign_imports", on_delete: :cascade
  add_foreign_key "email_campaign_import_issues", "email_campaigns", on_delete: :cascade
  add_foreign_key "email_campaign_imports", "email_campaigns"
  add_foreign_key "email_campaign_recipients", "contacts", on_delete: :nullify, validate: false
  add_foreign_key "email_campaign_recipients", "email_campaigns"
  add_foreign_key "email_campaign_template_imports", "accounts", on_delete: :cascade
  add_foreign_key "email_campaign_template_imports", "email_campaign_templates", on_delete: :nullify
  add_foreign_key "email_campaign_templates", "accounts"
  add_foreign_key "email_campaigns", "accounts"
  add_foreign_key "email_campaigns", "email_lists", on_delete: :nullify
  add_foreign_key "email_campaigns", "email_sender_identities", column: "sender_identity_id"
  add_foreign_key "email_campaigns", "inboxes", column: "reply_to_inbox_id", on_delete: :nullify, validate: false
  add_foreign_key "email_campaigns", "inboxes", column: "sender_inbox_id", on_delete: :nullify
  add_foreign_key "email_events", "email_campaign_recipients", column: "recipient_id"
  add_foreign_key "email_lists", "accounts"
  add_foreign_key "email_lists", "labels", on_delete: :cascade
  add_foreign_key "email_protection_maintenance_runs", "accounts", on_delete: :cascade
  add_foreign_key "email_reputation_states", "accounts", on_delete: :cascade
  add_foreign_key "email_sender_identities", "accounts"
  add_foreign_key "email_suppression_states", "accounts", on_delete: :cascade
  add_foreign_key "email_suppressions", "accounts"
  add_foreign_key "email_template_import_ai_quotas", "accounts", on_delete: :cascade
  add_foreign_key "envios_ao_cliente", "accounts"
  add_foreign_key "envios_ao_cliente", "contacts", on_delete: :cascade
  add_foreign_key "etiquetas_nomes", "accounts", on_delete: :cascade
  add_foreign_key "etiquetas_nomes", "labels", on_delete: :cascade
  add_foreign_key "fidelidade_cupom_codigos", "accounts"
  add_foreign_key "fidelidade_cupom_codigos", "contacts", on_delete: :cascade
  add_foreign_key "fidelidade_cupom_codigos", "fidelidade_cupons", column: "cupom_id"
  add_foreign_key "fidelidade_cupom_codigos", "users", column: "usado_por_id", on_delete: :nullify
  add_foreign_key "fidelidade_cupons", "accounts"
  add_foreign_key "fidelidade_cupons", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "fidelidade_movimentos", "accounts"
  add_foreign_key "fidelidade_movimentos", "contacts", on_delete: :cascade
  add_foreign_key "fidelidade_movimentos", "fidelidade_programas", column: "programa_id"
  add_foreign_key "fidelidade_movimentos", "users", on_delete: :nullify
  add_foreign_key "fidelidade_programas", "accounts"
  add_foreign_key "fidelidade_programas", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "fidelidade_programas", "users", column: "updated_by_id", on_delete: :nullify
  add_foreign_key "fidelidade_saldos", "accounts"
  add_foreign_key "fidelidade_saldos", "contacts", on_delete: :cascade
  add_foreign_key "fidelidade_saldos", "fidelidade_programas", column: "programa_id"
  add_foreign_key "horarios_de_resposta", "accounts"
  add_foreign_key "horarios_de_resposta", "contacts", on_delete: :cascade
  add_foreign_key "idempotency_keys", "accounts"
  add_foreign_key "inboxes", "portals"
  add_foreign_key "instagram_portas", "accounts", on_delete: :cascade
  add_foreign_key "instagram_portas", "inboxes", on_delete: :cascade
  add_foreign_key "mcp_integration_tokens", "account_users", on_delete: :nullify
  add_foreign_key "mcp_integration_tokens", "accounts"
  add_foreign_key "mcp_integration_tokens", "custom_roles", on_delete: :nullify
  add_foreign_key "mcp_integration_tokens", "users", column: "created_by_id", on_delete: :nullify
  add_foreign_key "relacionamentos_campos_preenchidos", "campaign_import_rows", on_delete: :cascade
  add_foreign_key "relacionamentos_compras", "accounts"
  add_foreign_key "relacionamentos_compras", "contacts", on_delete: :cascade
  add_foreign_key "relacionamentos_documentos", "accounts"
  add_foreign_key "relacionamentos_documentos", "companies", on_delete: :cascade
  add_foreign_key "relacionamentos_documentos", "contacts", on_delete: :cascade
  add_foreign_key "shopify_custom_apps", "accounts"
  add_foreign_key "user_sessions", "users"
  add_foreign_key "waha_conexoes", "accounts", on_delete: :cascade
  add_foreign_key "waha_conexoes", "inboxes", on_delete: :cascade
  add_foreign_key "waha_conexoes", "users", column: "reconectada_por_id", on_delete: :nullify
  add_foreign_key "waha_trazidas", "accounts", on_delete: :cascade
  add_foreign_key "waha_trazidas", "inboxes", on_delete: :cascade
  add_foreign_key "waha_trazidas", "users", on_delete: :nullify
  add_foreign_key "whatsapp_api_campaign_recipients", "accounts"
  add_foreign_key "whatsapp_api_campaign_recipients", "contacts", on_delete: :cascade
  add_foreign_key "whatsapp_api_campaign_recipients", "conversations", on_delete: :cascade
  add_foreign_key "whatsapp_api_campaign_recipients", "inboxes", on_delete: :nullify
  add_foreign_key "whatsapp_api_campaign_recipients", "messages"
  add_foreign_key "whatsapp_api_campaign_recipients", "whatsapp_api_campaigns"
  add_foreign_key "whatsapp_api_campaigns", "accounts"
  add_foreign_key "whatsapp_api_campaigns", "inboxes", on_delete: :nullify
  add_foreign_key "whatsapp_api_campaigns", "users", column: "created_by_id"
  add_foreign_key "whatsapp_api_campaigns", "whatsapp_api_message_templates"
  add_foreign_key "whatsapp_api_message_templates", "accounts"
  add_foreign_key "whatsapp_api_message_templates", "inboxes", on_delete: :nullify
  add_foreign_key "whatsapp_api_message_templates", "users", column: "created_by_id"
  add_foreign_key "whatsapp_api_message_templates", "users", column: "updated_by_id"
  add_foreign_key "whatsapp_proxy_assignments", "accounts", on_delete: :cascade
  add_foreign_key "whatsapp_template_profiles", "accounts", on_delete: :cascade
  add_foreign_key "whatsapp_template_profiles", "inboxes", on_delete: :cascade
  add_foreign_key "whatsapp_template_profiles", "users", column: "created_by_id", on_delete: :nullify
  # no candidate create_trigger statement could be found, creating an adapter-specific one
  execute(<<-SQL)
CREATE OR REPLACE FUNCTION public.autonomia_aceites_de_agente_append_only()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$ BEGIN RAISE EXCEPTION 'autonomia_aceites_de_agente: registro append-only, % recusado', TG_OP; END; $function$
  SQL

  # no candidate create_trigger statement could be found, creating an adapter-specific one
  execute("CREATE TRIGGER autonomia_aceites_de_agente_append_only_row BEFORE DELETE OR UPDATE ON \"autonomia_aceites_de_agente\" FOR EACH ROW EXECUTE FUNCTION autonomia_aceites_de_agente_append_only()")

  # no candidate create_trigger statement could be found, creating an adapter-specific one
  execute("CREATE TRIGGER autonomia_aceites_de_agente_append_only_truncate BEFORE TRUNCATE ON \"autonomia_aceites_de_agente\" FOR EACH STATEMENT EXECUTE FUNCTION autonomia_aceites_de_agente_append_only()")

  # no candidate create_trigger statement could be found, creating an adapter-specific one
  execute(<<-SQL)
CREATE OR REPLACE FUNCTION public.email_reputation_audit_append_only()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$ BEGIN RAISE EXCEPTION 'email reputation audit is append-only'; END; $function$
  SQL

  # no candidate create_trigger statement could be found, creating an adapter-specific one
  execute("CREATE TRIGGER email_reputation_audit_append_only BEFORE DELETE OR UPDATE ON \"email_reputation_audits\" FOR EACH ROW EXECUTE FUNCTION email_reputation_audit_append_only()")

  # no candidate create_trigger statement could be found, creating an adapter-specific one
  execute(<<-SQL)
CREATE OR REPLACE FUNCTION public.email_reputation_snapshot_immutable()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$ BEGIN IF OLD.triggered_at IS NOT NULL AND NOT (NOT OLD.blocked AND NEW.blocked) AND (NEW.triggered_at IS DISTINCT FROM OLD.triggered_at OR NEW.trigger_snapshot IS DISTINCT FROM OLD.trigger_snapshot) THEN RAISE EXCEPTION 'email reputation trigger snapshot is immutable'; END IF; RETURN NEW; END; $function$
  SQL

  # no candidate create_trigger statement could be found, creating an adapter-specific one
  execute("CREATE TRIGGER email_reputation_snapshot_immutable BEFORE UPDATE ON \"email_reputation_states\" FOR EACH ROW EXECUTE FUNCTION email_reputation_snapshot_immutable()")

  # no candidate create_trigger statement could be found, creating an adapter-specific one
  execute(<<-SQL)
CREATE OR REPLACE FUNCTION public.whatsapp_out_of_window_sends_append_only()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$ BEGIN RAISE EXCEPTION 'whatsapp_out_of_window_sends: registro append-only, % recusado', TG_OP; END; $function$
  SQL

  # no candidate create_trigger statement could be found, creating an adapter-specific one
  execute("CREATE TRIGGER whatsapp_out_of_window_sends_append_only_row BEFORE DELETE OR UPDATE ON \"whatsapp_out_of_window_sends\" FOR EACH ROW EXECUTE FUNCTION whatsapp_out_of_window_sends_append_only()")

  # no candidate create_trigger statement could be found, creating an adapter-specific one
  execute("CREATE TRIGGER whatsapp_out_of_window_sends_append_only_truncate BEFORE TRUNCATE ON \"whatsapp_out_of_window_sends\" FOR EACH STATEMENT EXECUTE FUNCTION whatsapp_out_of_window_sends_append_only()")

  # no candidate create_trigger statement could be found, creating an adapter-specific one
  execute(<<-SQL)
CREATE OR REPLACE FUNCTION public.whatsapp_template_consents_append_only()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$ BEGIN RAISE EXCEPTION 'whatsapp_template_consents: registro append-only, % recusado', TG_OP; END; $function$
  SQL

  # no candidate create_trigger statement could be found, creating an adapter-specific one
  execute("CREATE TRIGGER whatsapp_template_consents_append_only_row BEFORE DELETE OR UPDATE ON \"whatsapp_template_consents\" FOR EACH ROW EXECUTE FUNCTION whatsapp_template_consents_append_only()")

  # no candidate create_trigger statement could be found, creating an adapter-specific one
  execute("CREATE TRIGGER whatsapp_template_consents_append_only_truncate BEFORE TRUNCATE ON \"whatsapp_template_consents\" FOR EACH STATEMENT EXECUTE FUNCTION whatsapp_template_consents_append_only()")

  create_trigger("accounts_after_insert_row_tr", :generated => true, :compatibility => 1).
      on("accounts").
      after(:insert).
      for_each(:row) do
    "execute format('create sequence IF NOT EXISTS conv_dpid_seq_%s', NEW.id);"
  end

  create_trigger("conversations_before_insert_row_tr", :generated => true, :compatibility => 1).
      on("conversations").
      before(:insert).
      for_each(:row) do
    "NEW.display_id := nextval('conv_dpid_seq_' || NEW.account_id);"
  end

  create_trigger("camp_dpid_before_insert", :generated => true, :compatibility => 1).
      on("accounts").
      name("camp_dpid_before_insert").
      after(:insert).
      for_each(:row) do
    "execute format('create sequence IF NOT EXISTS camp_dpid_seq_%s', NEW.id);"
  end

  create_trigger("campaigns_before_insert_row_tr", :generated => true, :compatibility => 1).
      on("campaigns").
      before(:insert).
      for_each(:row) do
    "NEW.display_id := nextval('camp_dpid_seq_' || NEW.account_id);"
  end

end
