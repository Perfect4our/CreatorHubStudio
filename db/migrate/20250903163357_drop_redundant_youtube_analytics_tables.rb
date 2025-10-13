# Migration to drop redundant YouTube analytics tables after data consolidation
# Run this AFTER ConsolidateYoutubeAnalyticsTables migration
class DropRedundantYoutubeAnalyticsTables < ActiveRecord::Migration[8.0]
  def up
    # Drop tables that are now redundant after consolidation
    
    # daily_view_trackings - functionality moved to youtube_daily_metrics
    drop_table :daily_view_trackings if table_exists?(:daily_view_trackings)
    
    # youtube_view_snapshots - functionality moved to youtube_daily_metrics  
    drop_table :youtube_view_snapshots if table_exists?(:youtube_view_snapshots)
    
    # youtube_analytics_data - raw JSON data, keeping comprehensive analytics instead
    drop_table :youtube_analytics_data if table_exists?(:youtube_analytics_data)
    
    puts "✅ Dropped redundant YouTube analytics tables"
  end

  def down
    # Recreate the dropped tables (data will be lost)
    
    create_table :daily_view_trackings, force: :cascade do |t|
      t.bigint :subscription_id, null: false
      t.date :tracked_date, null: false
      t.bigint :total_views, default: 0
      t.bigint :total_subscribers, default: 0
      t.bigint :daily_view_gain, default: 0
      t.bigint :daily_subscriber_gain, default: 0
      t.decimal :estimated_revenue, precision: 10, scale: 2, default: "0.0"
      t.json :video_performance
      t.json :platform_metadata
      t.datetime :created_at, null: false
      t.datetime :updated_at, null: false
      t.date :date
      t.string :platform
      
      t.index [:subscription_id, :tracked_date], name: "index_daily_tracking_unique", unique: true
      t.index [:subscription_id], name: "index_daily_view_trackings_on_subscription_id"
      t.index [:tracked_date], name: "index_daily_view_trackings_on_tracked_date"
    end

    create_table :youtube_view_snapshots, force: :cascade do |t|
      t.bigint :user_id, null: false
      t.date :snapshot_date, null: false
      t.integer :total_views, null: false
      t.string :source, null: false
      t.datetime :created_at, null: false
      t.datetime :updated_at, null: false
      
      t.index [:user_id, :snapshot_date], name: "index_youtube_view_snapshots_on_user_id_and_snapshot_date", unique: true
      t.index [:user_id], name: "index_youtube_view_snapshots_on_user_id"
    end

    create_table :youtube_analytics_data, force: :cascade do |t|
      t.bigint :subscription_id, null: false
      t.string :channel_id, null: false
      t.date :date, null: false
      t.integer :views, default: 0
      t.integer :subscribers_gained, default: 0
      t.integer :subscribers_lost, default: 0
      t.integer :net_subscribers, default: 0
      t.decimal :estimated_revenue, precision: 10, scale: 4, default: "0.0"
      t.decimal :ad_revenue, precision: 10, scale: 4, default: "0.0"
      t.decimal :red_revenue, precision: 10, scale: 4, default: "0.0"
      t.integer :estimated_minutes_watched, default: 0
      t.text :raw_analytics_data
      t.datetime :fetched_at, null: false
      t.datetime :created_at, null: false
      t.datetime :updated_at, null: false
      t.text :access_token
      t.text :refresh_token
      t.datetime :expires_at
      
      t.index [:subscription_id, :date], name: "index_youtube_analytics_data_on_subscription_id_and_date", unique: true
      t.index [:subscription_id], name: "index_youtube_analytics_data_on_subscription_id"
      t.index [:channel_id, :date], name: "index_youtube_analytics_data_on_channel_id_and_date"
      t.index [:date], name: "index_youtube_analytics_data_on_date"
    end

    # Add foreign keys
    add_foreign_key :daily_view_trackings, :subscriptions
    add_foreign_key :youtube_view_snapshots, :users
    add_foreign_key :youtube_analytics_data, :subscriptions
    
    puts "⚠️ Recreated tables but data was lost during consolidation"
  end
end