# Migration: Create YouTube Quota Tracking Table
#
# Purpose: Track daily YouTube API quota usage to prevent exceeding limits
#
# YouTube API has a daily quota limit of 10,000 units (default free tier).
# This table tracks usage across different API types:
# - data_api: YouTube Data API v3 (public stats, videos, channels)
# - analytics_api: YouTube Analytics API (detailed analytics, requires OAuth)
#
# Usage Example:
#   YoutubeQuotaTracking.increment_usage('data_api', 1)
#   remaining = YoutubeQuotaTracking.quota_remaining('data_api')
#
class CreateYoutubeQuotaTracking < ActiveRecord::Migration[8.0]
  def change
    create_table :youtube_quota_trackings do |t|
      # Date for tracking (one record per API type per day)
      t.date :date, null: false, comment: "Date of quota usage (UTC)"
      
      # API type (data_api or analytics_api)
      t.string :api_type, null: false, comment: "API type: 'data_api' or 'analytics_api'"
      
      # Quota tracking
      t.integer :quota_used, default: 0, null: false, comment: "Total quota units used today"
      t.integer :quota_limit, default: 10000, null: false, comment: "Daily quota limit"
      
      # Timestamp for last update
      t.datetime :last_updated_at, comment: "When quota was last incremented"
      
      # Standard timestamps
      t.timestamps
    end
    
    # Unique constraint: one record per date per API type
    add_index :youtube_quota_trackings, 
              [:date, :api_type], 
              unique: true, 
              name: 'idx_quota_tracking_date_api_type'
    
    # Index for date-based queries
    add_index :youtube_quota_trackings, 
              :date, 
              name: 'idx_quota_tracking_date'
    
    # Index for API type queries
    add_index :youtube_quota_trackings, 
              :api_type, 
              name: 'idx_quota_tracking_api_type'
  end
end

