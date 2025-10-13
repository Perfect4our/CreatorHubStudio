# Migration: Create YouTube Channel Snapshots Table
# Purpose: Store point-in-time snapshots of cumulative YouTube channel statistics
# from the YouTube Data API v3 (channels.list endpoint).
#
# This table stores CUMULATIVE totals (not daily deltas) for historical tracking
# and estimation purposes. Daily deltas are calculated from consecutive snapshots.
#
# Key Design Decisions:
# - Uses cumulative_* naming to clearly indicate these are totals, not deltas
# - Includes subscription_id to support multi-channel users
# - Includes channel_id for redundancy and direct API correlation
# - Uses snapshot_at (datetime) instead of snapshot_date for sub-daily granularity
# - Cascading deletes ensure cleanup when users/subscriptions are removed
class CreateYoutubeChannelSnapshots < ActiveRecord::Migration[8.0]
  def change
    create_table :youtube_channel_snapshots do |t|
      # Foreign key relationships
      t.bigint :user_id, null: false, comment: "User who owns this YouTube channel"
      t.bigint :subscription_id, null: false, comment: "YouTube subscription this snapshot belongs to"
      
      # Channel identification
      t.string :channel_id, null: false, comment: "YouTube channel ID (e.g., UCxxxxx)"
      
      # Cumulative statistics (totals at snapshot time)
      t.bigint :cumulative_views, null: false, default: 0, comment: "Total all-time views at snapshot time"
      t.integer :cumulative_subscribers, comment: "Total all-time subscribers at snapshot time"
      t.integer :video_count, comment: "Total number of videos at snapshot time"
      
      # Snapshot metadata
      t.datetime :snapshot_at, null: false, comment: "When this snapshot was captured (UTC)"
      t.string :source, default: 'data_api', comment: "Data source: 'data_api' (public API) or 'analytics_api'"
      
      # Timestamps
      t.timestamps
    end
    
    # Indexes for efficient querying
    
    # Primary query pattern: Get snapshots for a subscription over time
    add_index :youtube_channel_snapshots, 
              [:subscription_id, :snapshot_at], 
              name: 'idx_channel_snapshots_sub_time'
    
    # Query pattern: Get snapshots for a specific channel over time
    add_index :youtube_channel_snapshots, 
              [:channel_id, :snapshot_at], 
              name: 'idx_channel_snapshots_channel_time'
    
    # Query pattern: Date range queries across all channels
    add_index :youtube_channel_snapshots, 
              :snapshot_at, 
              name: 'idx_channel_snapshots_time'
    
    # Query pattern: Get all snapshots for a user
    add_index :youtube_channel_snapshots, 
              :user_id, 
              name: 'idx_channel_snapshots_user'
    
    # Foreign key constraints with cascading deletes
    # When a user is deleted, all their snapshots are deleted
    add_foreign_key :youtube_channel_snapshots, 
                    :users, 
                    on_delete: :cascade
    
    # When a subscription is deleted, all its snapshots are deleted
    add_foreign_key :youtube_channel_snapshots, 
                    :subscriptions, 
                    on_delete: :cascade
  end
end

