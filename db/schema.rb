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

ActiveRecord::Schema[8.0].define(version: 2025_10_14_000000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "ai_cache_entries", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "key_hash", null: false
    t.string "prompt_type", null: false
    t.text "prompt_content_hash", null: false
    t.text "response_content", null: false
    t.integer "token_count", default: 0
    t.decimal "cost_estimate", precision: 8, scale: 4, default: "0.0"
    t.integer "hit_count", default: 0
    t.datetime "last_accessed_at"
    t.datetime "expires_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["expires_at"], name: "index_ai_cache_entries_on_expires_at"
    t.index ["last_accessed_at"], name: "index_ai_cache_entries_on_last_accessed_at"
    t.index ["user_id", "key_hash"], name: "index_ai_cache_entries_on_user_id_and_key_hash", unique: true
    t.index ["user_id", "prompt_type"], name: "index_ai_cache_entries_on_user_id_and_prompt_type"
    t.index ["user_id"], name: "index_ai_cache_entries_on_user_id"
  end

  create_table "ai_chat_systems", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "analytics_snapshots", force: :cascade do |t|
    t.bigint "subscription_id", null: false
    t.integer "follower_count"
    t.integer "total_views"
    t.integer "total_likes"
    t.integer "revenue_cents"
    t.date "snapshot_date"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["subscription_id", "snapshot_date"], name: "index_analytics_snapshots_on_subscription_and_date"
    t.index ["subscription_id"], name: "index_analytics_snapshots_on_subscription_id"
  end

  create_table "connected_accounts", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "type"
    t.string "platform", null: false
    t.string "external_uid"
    t.text "access_token"
    t.text "refresh_token"
    t.datetime "expires_at"
    t.text "scope"
    t.jsonb "token_meta", default: {}
    t.string "connection_state", default: "disconnected", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["type"], name: "index_connected_accounts_on_type"
    t.index ["user_id", "platform", "external_uid"], name: "idx_connected_accounts_user_platform_uid", unique: true
    t.index ["user_id"], name: "index_connected_accounts_on_user_id"
  end

  create_table "daily_stats", force: :cascade do |t|
    t.bigint "subscription_id", null: false
    t.date "date"
    t.integer "views"
    t.integer "followers"
    t.decimal "revenue"
    t.string "platform"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["subscription_id", "date"], name: "index_daily_stats_on_subscription_and_date"
    t.index ["subscription_id", "id"], name: "index_daily_stats_on_subscription_and_id"
    t.index ["subscription_id"], name: "index_daily_stats_on_subscription_id"
  end

  create_table "feedbacks", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "feedback_type"
    t.string "title"
    t.text "content"
    t.string "status"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "admin_notes"
    t.index ["user_id"], name: "index_feedbacks_on_user_id"
  end

  create_table "notification_preferences", force: :cascade do |t|
    t.bigint "user_id", null: false, comment: "User who owns these preferences"
    t.boolean "analytics_enabled", default: true, null: false, comment: "Receive analytics and insights notifications"
    t.boolean "milestones_enabled", default: true, null: false, comment: "Receive milestone achievement notifications"
    t.boolean "platform_enabled", default: true, null: false, comment: "Receive platform connection/status notifications"
    t.boolean "account_enabled", default: true, null: false, comment: "Receive account-related notifications"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_notification_preferences_on_user_id"
    t.index ["user_id"], name: "index_notification_preferences_on_user_id_unique", unique: true
  end

  create_table "notifications", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "title", null: false
    t.text "message", null: false
    t.string "category", default: "general"
    t.datetime "read_at"
    t.string "link"
    t.string "icon", default: "fa-bell"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.integer "priority", default: 1, comment: "Priority level (1=low, 2=normal, 3=high, 4=urgent)"
    t.string "action_url", comment: "Optional URL for notification action"
    t.string "action_label", comment: "Label for action button/link"
    t.json "metadata", default: {}, comment: "Additional metadata as JSON"
    t.index ["category"], name: "index_notifications_on_category"
    t.index ["user_id", "created_at"], name: "index_notifications_on_user_id_and_created_at"
    t.index ["user_id", "priority"], name: "index_notifications_on_user_id_and_priority"
    t.index ["user_id", "read_at"], name: "index_notifications_on_user_id_and_read_at"
    t.index ["user_id"], name: "index_notifications_on_user_id"
  end

  create_table "share_links", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "token"
    t.datetime "expires_at"
    t.json "dashboard_data"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["token"], name: "index_share_links_on_token"
    t.index ["user_id"], name: "index_share_links_on_user_id"
  end

  create_table "strategy_profiles", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "name", null: false
    t.text "description"
    t.text "memory_summary", default: ""
    t.boolean "is_default", default: false
    t.json "settings", default: {}
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["name"], name: "index_strategy_profiles_on_name"
    t.index ["user_id", "is_default"], name: "index_strategy_profiles_on_user_id_and_is_default"
    t.index ["user_id"], name: "index_strategy_profiles_on_user_id"
  end

  create_table "subscriber_edit_logs", force: :cascade do |t|
    t.bigint "subscription_id", null: false
    t.bigint "user_id", null: false
    t.bigint "old_count", null: false
    t.bigint "new_count", null: false
    t.string "reason", default: "manual_edit"
    t.text "notes"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["subscription_id", "created_at"], name: "index_subscriber_edit_logs_on_subscription_id_and_created_at"
    t.index ["subscription_id"], name: "index_subscriber_edit_logs_on_subscription_id"
    t.index ["user_id", "created_at"], name: "index_subscriber_edit_logs_on_user_id_and_created_at"
    t.index ["user_id"], name: "index_subscriber_edit_logs_on_user_id"
  end

  create_table "subscriptions", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "tiktok_uid"
    t.string "auth_token"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "refresh_token"
    t.datetime "expires_at"
    t.string "scope"
    t.string "platform"
    t.boolean "active", default: true
    t.boolean "enable_realtime", default: true
    t.string "account_name"
    t.string "account_username"
    t.string "channel_id"
    t.datetime "last_analytics_sync"
    t.boolean "analytics_data_available", default: false
    t.text "analytics_sync_error"
    t.integer "token_refresh_failures", default: 0
    t.text "last_error"
    t.datetime "deactivated_at"
    t.datetime "last_synced_at"
    t.boolean "initial_jobs_enqueued", default: false, null: false
    t.bigint "current_subscriber_count", default: 0
    t.integer "daily_subscriber_gain", default: 0
    t.integer "daily_subscriber_loss", default: 0
    t.datetime "subscriber_count_updated_at"
    t.float "hourly_subscriber_velocity"
    t.datetime "last_velocity_check"
    t.string "google_account_id"
    t.boolean "initial_sync_needed", default: true, null: false
    t.string "connection_status", default: "active"
    t.datetime "last_data_fetch"
    t.integer "data_quality_score", default: 100
    t.bigint "connection_id"
    t.integer "channel_discovery_order"
    t.integer "data_version", default: 1, null: false
    t.boolean "manual_subscriber_override", default: false
    t.datetime "manual_subscriber_override_at"
    t.bigint "manual_override_count"
    t.index ["connection_id"], name: "idx_subscriptions_connection_id"
    t.index ["last_analytics_sync"], name: "index_subscriptions_on_last_analytics_sync"
    t.index ["manual_subscriber_override"], name: "index_subscriptions_on_manual_subscriber_override"
    t.index ["token_refresh_failures"], name: "index_subscriptions_on_token_refresh_failures"
    t.index ["user_id", "active"], name: "index_subscriptions_on_user_and_active"
    t.index ["user_id", "google_account_id", "platform"], name: "idx_subscriptions_user_google_platform"
    t.index ["user_id", "platform", "active"], name: "index_subscriptions_on_user_platform_active"
    t.index ["user_id", "platform", "channel_id"], name: "index_subscriptions_on_user_platform_channel", unique: true
    t.index ["user_id", "platform", "channel_id"], name: "index_subscriptions_unique_active_per_user_platform_channel", unique: true, where: "(active = true)"
    t.index ["user_id", "platform", "connection_status"], name: "idx_subscriptions_user_platform_connection"
    t.index ["user_id", "platform"], name: "index_subscriptions_on_user_platform"
    t.index ["user_id"], name: "index_subscriptions_on_user_id"
  end

  create_table "sync_sessions", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "provider", null: false
    t.string "external_account_id"
    t.string "status", default: "queued", null: false
    t.integer "progress", default: 0, null: false
    t.jsonb "meta", default: {}, null: false
    t.string "error"
    t.datetime "started_at"
    t.datetime "finished_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id", "status"], name: "index_sync_sessions_on_user_id_and_status"
    t.index ["user_id"], name: "index_sync_sessions_on_user_id"
  end

  create_table "tik_tok_videos", force: :cascade do |t|
    t.bigint "subscription_id", null: false
    t.string "video_id"
    t.string "title"
    t.integer "view_count"
    t.integer "like_count"
    t.integer "comment_count"
    t.integer "share_count"
    t.datetime "created_at_tiktok"
    t.string "thumbnail_url"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "description"
    t.integer "duration"
    t.string "share_url"
    t.text "embed_html"
    t.string "embed_link"
    t.string "music_id"
    t.text "effect_ids"
    t.text "hashtag_names"
    t.string "username"
    t.string "region_code"
    t.decimal "engagement_rate"
    t.index ["subscription_id", "created_at_tiktok"], name: "index_tik_tok_videos_on_subscription_and_date"
    t.index ["subscription_id"], name: "index_tik_tok_videos_on_subscription_id"
  end

  create_table "user_memories", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "strategy_profile_id", null: false
    t.string "memory_type", default: "conversation", null: false
    t.text "content", null: false
    t.json "metadata", default: {}
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["strategy_profile_id", "memory_type"], name: "index_user_memories_on_strategy_profile_id_and_memory_type"
    t.index ["strategy_profile_id"], name: "index_user_memories_on_strategy_profile_id"
    t.index ["user_id", "created_at"], name: "index_user_memories_on_user_id_and_created_at"
    t.index ["user_id", "strategy_profile_id"], name: "index_user_memories_on_user_id_and_strategy_profile_id"
    t.index ["user_id"], name: "index_user_memories_on_user_id"
  end

  create_table "users", force: :cascade do |t|
    t.string "email"
    t.string "name"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "encrypted_password", default: "", null: false
    t.string "reset_password_token"
    t.datetime "reset_password_sent_at"
    t.datetime "remember_created_at"
    t.boolean "admin", default: false, null: false
    t.boolean "permanent_subscription", default: false, null: false
    t.string "stripe_customer_id"
    t.string "subscription_status"
    t.datetime "current_period_end"
    t.string "plan_name"
    t.boolean "cancel_at_period_end"
    t.string "stripe_subscription_id"
    t.datetime "billing_viewed_at"
    t.datetime "subscription_status_acknowledged_at"
    t.string "uid"
    t.string "timezone"
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
  end

  create_table "youtube_accounts", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "google_uid"
    t.text "access_token"
    t.text "refresh_token"
    t.datetime "expires_at"
    t.text "scope"
    t.jsonb "token_meta", default: {}, null: false
    t.string "connection_state", default: "disconnected", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["google_uid"], name: "index_youtube_accounts_on_google_uid"
    t.index ["user_id", "google_uid"], name: "index_youtube_accounts_on_user_id_and_google_uid"
    t.index ["user_id"], name: "index_youtube_accounts_on_user_id"
  end

  create_table "youtube_analytics_refresh_jobs", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "status", default: "pending", null: false
    t.text "message"
    t.string "job_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["created_at"], name: "index_youtube_analytics_refresh_jobs_on_created_at"
    t.index ["job_id"], name: "index_youtube_analytics_refresh_jobs_on_job_id"
    t.index ["status"], name: "index_youtube_analytics_refresh_jobs_on_status"
    t.index ["user_id"], name: "index_youtube_analytics_refresh_jobs_on_user_id"
  end

  create_table "youtube_analytics_snapshots", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "platform", null: false
    t.date "analytics_date", null: false
    t.integer "views", default: 0, null: false
    t.float "watch_time_hours", default: 0.0, null: false
    t.integer "subscribers_gained", default: 0, null: false
    t.decimal "estimated_revenue_usd", precision: 8, scale: 2, default: "0.0", null: false
    t.jsonb "raw_payload"
    t.datetime "fetched_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["analytics_date"], name: "index_youtube_analytics_snapshots_on_analytics_date"
    t.index ["user_id", "platform", "analytics_date"], name: "index_youtube_snapshots_on_user_platform_date", unique: true
    t.index ["user_id"], name: "index_youtube_analytics_snapshots_on_user_id"
  end

  create_table "youtube_api_logs", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "operation", null: false
    t.date "analytics_date"
    t.text "error_message"
    t.jsonb "metadata"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["analytics_date"], name: "index_youtube_api_logs_on_analytics_date"
    t.index ["operation"], name: "index_youtube_api_logs_on_operation"
    t.index ["user_id"], name: "index_youtube_api_logs_on_user_id"
  end

  create_table "youtube_channel_snapshots", force: :cascade do |t|
    t.bigint "user_id", null: false, comment: "User who owns this YouTube channel"
    t.bigint "subscription_id", null: false, comment: "YouTube subscription this snapshot belongs to"
    t.string "channel_id", null: false, comment: "YouTube channel ID (e.g., UCxxxxx)"
    t.bigint "cumulative_views", default: 0, null: false, comment: "Total all-time views at snapshot time"
    t.integer "cumulative_subscribers", comment: "Total all-time subscribers at snapshot time"
    t.integer "video_count", comment: "Total number of videos at snapshot time"
    t.datetime "snapshot_at", null: false, comment: "When this snapshot was captured (UTC)"
    t.string "source", default: "data_api", comment: "Data source: 'data_api' (public API) or 'analytics_api'"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["channel_id", "snapshot_at"], name: "idx_channel_snapshots_channel_time"
    t.index ["snapshot_at"], name: "idx_channel_snapshots_time"
    t.index ["subscription_id", "snapshot_at"], name: "idx_channel_snapshots_sub_time"
    t.index ["user_id"], name: "idx_channel_snapshots_user"
  end

  create_table "youtube_channel_stats", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "channel_id", null: false
    t.datetime "fetched_at", null: false
    t.integer "total_views"
    t.integer "watch_time_minutes"
    t.integer "subscribers_gained"
    t.integer "revenue_cents"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id", "channel_id"], name: "index_yt_channel_stats_on_user_and_channel", unique: true
    t.index ["user_id"], name: "index_youtube_channel_stats_on_user_id"
  end

  create_table "youtube_comprehensive_analytics", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "subscription_id", null: false
    t.date "date"
    t.integer "views"
    t.float "estimated_minutes_watched"
    t.float "average_view_duration"
    t.float "average_view_percentage"
    t.integer "subscribers_gained"
    t.integer "subscribers_lost"
    t.integer "likes"
    t.integer "dislikes"
    t.integer "shares"
    t.integer "comments"
    t.integer "playlist_adds"
    t.integer "playlist_removes"
    t.float "annotation_ctr"
    t.float "annotation_close_rate"
    t.decimal "estimated_revenue"
    t.json "traffic_sources"
    t.json "demographics"
    t.json "geography"
    t.json "device_breakdown"
    t.json "search_terms"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["subscription_id", "date"], name: "idx_yt_comprehensive_sub_date"
    t.index ["subscription_id"], name: "index_youtube_comprehensive_analytics_on_subscription_id"
    t.index ["user_id", "date"], name: "idx_yt_comprehensive_user_date"
    t.index ["user_id"], name: "index_youtube_comprehensive_analytics_on_user_id"
  end

  create_table "youtube_connections", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.string "status", default: "processing", null: false
    t.integer "channels_found", default: 0
    t.integer "channels_processed", default: 0
    t.integer "channels_total", default: 0
    t.jsonb "token_data", default: {}
    t.datetime "started_at"
    t.datetime "completed_at"
    t.datetime "failed_at"
    t.text "error_message"
    t.string "google_account_id"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["google_account_id"], name: "index_youtube_connections_on_google_account_id"
    t.index ["started_at"], name: "index_youtube_connections_on_started_at"
    t.index ["user_id", "created_at"], name: "index_youtube_connections_on_user_id_and_created_at"
    t.index ["user_id", "status"], name: "index_youtube_connections_on_user_id_and_status"
    t.index ["user_id"], name: "index_youtube_connections_on_user_id"
  end

  create_table "youtube_daily_metrics", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.date "analytics_date", null: false
    t.integer "views"
    t.float "watch_time_hours"
    t.integer "subscribers"
    t.decimal "revenue", precision: 8, scale: 2
    t.integer "api_status", default: 0, null: false
    t.text "error_message"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "channel_id"
    t.date "date"
    t.integer "watch_time_minutes"
    t.integer "revenue_cents"
    t.string "source"
    t.string "status"
    t.bigint "subscription_id"
    t.index ["channel_id", "date"], name: "index_yt_daily_metrics_on_channel_and_date"
    t.index ["subscription_id", "analytics_date", "api_status"], name: "idx_yt_metrics_sub_date_status_multi"
    t.index ["subscription_id", "analytics_date"], name: "idx_on_subscription_id_analytics_date_c1f4bc0359", unique: true
    t.index ["subscription_id"], name: "index_youtube_daily_metrics_on_subscription_id"
    t.index ["user_id", "analytics_date"], name: "idx_yt_metrics_user_date_multi"
    t.index ["user_id", "subscription_id", "analytics_date"], name: "idx_yt_metrics_user_sub_date"
    t.index ["user_id"], name: "index_youtube_daily_metrics_on_user_id"
  end

  create_table "youtube_quota_trackings", force: :cascade do |t|
    t.date "date", null: false, comment: "Date of quota usage (UTC)"
    t.string "api_type", null: false, comment: "API type: 'data_api' or 'analytics_api'"
    t.integer "quota_used", default: 0, null: false, comment: "Total quota units used today"
    t.integer "quota_limit", default: 10000, null: false, comment: "Daily quota limit"
    t.datetime "last_updated_at", comment: "When quota was last incremented"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["api_type"], name: "idx_quota_tracking_api_type"
    t.index ["date", "api_type"], name: "idx_quota_tracking_date_api_type", unique: true
    t.index ["date"], name: "idx_quota_tracking_date"
  end

  create_table "youtube_summaries", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.bigint "views"
    t.float "views_delta"
    t.float "watch_time_hours"
    t.float "watch_time_delta"
    t.integer "subscribers"
    t.float "subscribers_delta"
    t.float "revenue"
    t.float "revenue_delta"
    t.datetime "fetched_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id"], name: "index_youtube_summaries_on_user_id"
  end

  create_table "youtube_videos", force: :cascade do |t|
    t.bigint "subscription_id", null: false
    t.string "video_id", null: false
    t.string "title", null: false
    t.text "description"
    t.integer "view_count"
    t.integer "like_count"
    t.integer "comment_count"
    t.datetime "published_at"
    t.string "thumbnail_url"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["subscription_id", "video_id"], name: "index_youtube_videos_on_subscription_id_and_video_id", unique: true
    t.index ["subscription_id"], name: "index_youtube_videos_on_subscription_id"
  end

  create_table "youtube_view_spikes", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.date "analytics_date", null: false
    t.string "spike_type", null: false
    t.string "video_id"
    t.text "message"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "insight_text"
    t.index ["user_id", "analytics_date"], name: "index_yt_view_spikes_on_user_and_date", unique: true
    t.index ["user_id"], name: "index_youtube_view_spikes_on_user_id"
  end

  add_foreign_key "ai_cache_entries", "users"
  add_foreign_key "analytics_snapshots", "subscriptions"
  add_foreign_key "connected_accounts", "users"
  add_foreign_key "daily_stats", "subscriptions"
  add_foreign_key "feedbacks", "users"
  add_foreign_key "notification_preferences", "users"
  add_foreign_key "notifications", "users"
  add_foreign_key "share_links", "users"
  add_foreign_key "strategy_profiles", "users"
  add_foreign_key "subscriber_edit_logs", "subscriptions"
  add_foreign_key "subscriber_edit_logs", "users"
  add_foreign_key "subscriptions", "users"
  add_foreign_key "subscriptions", "youtube_connections", column: "connection_id"
  add_foreign_key "sync_sessions", "users"
  add_foreign_key "tik_tok_videos", "subscriptions"
  add_foreign_key "user_memories", "strategy_profiles"
  add_foreign_key "user_memories", "users"
  add_foreign_key "youtube_accounts", "users"
  add_foreign_key "youtube_analytics_refresh_jobs", "users"
  add_foreign_key "youtube_analytics_snapshots", "users"
  add_foreign_key "youtube_api_logs", "users"
  add_foreign_key "youtube_channel_snapshots", "subscriptions", on_delete: :cascade
  add_foreign_key "youtube_channel_snapshots", "users", on_delete: :cascade
  add_foreign_key "youtube_channel_stats", "users"
  add_foreign_key "youtube_comprehensive_analytics", "subscriptions"
  add_foreign_key "youtube_comprehensive_analytics", "users"
  add_foreign_key "youtube_connections", "users"
  add_foreign_key "youtube_daily_metrics", "subscriptions"
  add_foreign_key "youtube_daily_metrics", "users"
  add_foreign_key "youtube_summaries", "users"
  add_foreign_key "youtube_videos", "subscriptions"
  add_foreign_key "youtube_view_spikes", "users"
end
