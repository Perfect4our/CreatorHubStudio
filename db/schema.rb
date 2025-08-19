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

ActiveRecord::Schema[8.0].define(version: 2025_08_18_185440) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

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

  create_table "daily_view_trackings", force: :cascade do |t|
    t.bigint "subscription_id", null: false
    t.date "tracked_date", null: false
    t.bigint "total_views", default: 0
    t.bigint "total_subscribers", default: 0
    t.bigint "daily_view_gain", default: 0
    t.bigint "daily_subscriber_gain", default: 0
    t.decimal "estimated_revenue", precision: 10, scale: 2, default: "0.0"
    t.json "video_performance"
    t.json "platform_metadata"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.date "date"
    t.string "platform"
    t.index ["subscription_id", "id"], name: "index_daily_view_trackings_on_subscription_and_id"
    t.index ["subscription_id", "tracked_date"], name: "index_daily_tracking_lookup"
    t.index ["subscription_id", "tracked_date"], name: "index_daily_tracking_unique", unique: true
    t.index ["subscription_id", "tracked_date"], name: "index_daily_view_trackings_on_subscription_and_date"
    t.index ["subscription_id"], name: "index_daily_view_trackings_on_subscription_id"
    t.index ["tracked_date"], name: "index_daily_view_trackings_on_tracked_date"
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
    t.index ["last_analytics_sync"], name: "index_subscriptions_on_last_analytics_sync"
    t.index ["token_refresh_failures"], name: "index_subscriptions_on_token_refresh_failures"
    t.index ["user_id", "active"], name: "index_subscriptions_on_user_and_active"
    t.index ["user_id", "google_account_id", "platform"], name: "idx_subscriptions_user_google_platform"
    t.index ["user_id", "platform", "active"], name: "index_subscriptions_on_user_platform_active"
    t.index ["user_id", "platform", "channel_id"], name: "index_subscriptions_on_user_platform_channel", unique: true
    t.index ["user_id", "platform", "channel_id"], name: "index_subscriptions_unique_active_per_user_platform_channel", unique: true, where: "(active = true)"
    t.index ["user_id", "platform"], name: "index_subscriptions_on_user_platform"
    t.index ["user_id", "platform"], name: "index_subscriptions_unique_active_youtube_per_user", unique: true, where: "((active = true) AND ((platform)::text = 'youtube'::text))"
    t.index ["user_id"], name: "index_subscriptions_on_user_id"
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
    t.boolean "demo_mode", default: false, null: false
    t.index ["reset_password_token"], name: "index_users_on_reset_password_token", unique: true
  end

  create_table "youtube_analytics_data", force: :cascade do |t|
    t.bigint "subscription_id", null: false
    t.string "channel_id", null: false
    t.date "date", null: false
    t.integer "views", default: 0
    t.integer "subscribers_gained", default: 0
    t.integer "subscribers_lost", default: 0
    t.integer "net_subscribers", default: 0
    t.decimal "estimated_revenue", precision: 10, scale: 4, default: "0.0"
    t.decimal "ad_revenue", precision: 10, scale: 4, default: "0.0"
    t.decimal "red_revenue", precision: 10, scale: 4, default: "0.0"
    t.integer "estimated_minutes_watched", default: 0
    t.text "raw_analytics_data"
    t.datetime "fetched_at", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.text "access_token"
    t.text "refresh_token"
    t.datetime "expires_at"
    t.index ["channel_id", "date"], name: "index_youtube_analytics_data_on_channel_id_and_date"
    t.index ["date"], name: "index_youtube_analytics_data_on_date"
    t.index ["fetched_at"], name: "index_youtube_analytics_data_on_fetched_at"
    t.index ["subscription_id", "date"], name: "index_youtube_analytics_data_on_subscription_id_and_date", unique: true
    t.index ["subscription_id"], name: "index_youtube_analytics_data_on_subscription_id"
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
    t.index ["subscription_id", "analytics_date"], name: "idx_on_subscription_id_analytics_date_c1f4bc0359", unique: true
    t.index ["subscription_id"], name: "index_youtube_daily_metrics_on_subscription_id"
    t.index ["user_id"], name: "index_youtube_daily_metrics_on_user_id"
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

  create_table "youtube_view_snapshots", force: :cascade do |t|
    t.bigint "user_id", null: false
    t.date "snapshot_date", null: false
    t.integer "total_views", null: false
    t.string "source", null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["user_id", "snapshot_date"], name: "index_youtube_view_snapshots_on_user_id_and_snapshot_date", unique: true
    t.index ["user_id"], name: "index_youtube_view_snapshots_on_user_id"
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

  add_foreign_key "analytics_snapshots", "subscriptions"
  add_foreign_key "daily_stats", "subscriptions"
  add_foreign_key "daily_view_trackings", "subscriptions"
  add_foreign_key "share_links", "users"
  add_foreign_key "strategy_profiles", "users"
  add_foreign_key "subscriptions", "users"
  add_foreign_key "tik_tok_videos", "subscriptions"
  add_foreign_key "user_memories", "strategy_profiles"
  add_foreign_key "user_memories", "users"
  add_foreign_key "youtube_analytics_data", "subscriptions"
  add_foreign_key "youtube_analytics_refresh_jobs", "users"
  add_foreign_key "youtube_analytics_snapshots", "users"
  add_foreign_key "youtube_api_logs", "users"
  add_foreign_key "youtube_channel_stats", "users"
  add_foreign_key "youtube_daily_metrics", "subscriptions"
  add_foreign_key "youtube_daily_metrics", "users"
  add_foreign_key "youtube_summaries", "users"
  add_foreign_key "youtube_videos", "subscriptions"
  add_foreign_key "youtube_view_snapshots", "users"
  add_foreign_key "youtube_view_spikes", "users"
end
