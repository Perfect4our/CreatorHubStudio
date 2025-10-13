# Migration to consolidate duplicate YouTube analytics tables
# This migration merges data from multiple tables into youtube_daily_metrics as the single source of truth
class ConsolidateYoutubeAnalyticsTables < ActiveRecord::Migration[8.0]
  def up
    # First, ensure youtube_daily_metrics has all the necessary columns
    add_column_if_missing :youtube_daily_metrics, :source, :string, default: 'analytics_api'
    add_column_if_missing :youtube_daily_metrics, :status, :string, default: 'success'
    
    # Migrate data from daily_view_trackings to youtube_daily_metrics
    migrate_daily_view_trackings
    
    # Migrate useful data from youtube_view_snapshots to youtube_daily_metrics
    migrate_youtube_view_snapshots
    
    # Remove the now redundant youtube_analytics_data raw JSON storage
    # (we keep youtube_comprehensive_analytics for detailed analysis)
    
    puts "✅ Data migration completed successfully"
  end

  def down
    # This migration is not easily reversible since we're consolidating data
    # The original tables would need to be recreated and data redistributed
    raise ActiveRecord::IrreversibleMigration, "Cannot reverse consolidation of YouTube analytics tables"
  end

  private

  def add_column_if_missing(table_name, column_name, type, options = {})
    unless column_exists?(table_name, column_name)
      add_column table_name, column_name, type, **options
    end
  end

  def migrate_daily_view_trackings
    puts "🔄 Migrating data from daily_view_trackings to youtube_daily_metrics..."
    
    # Only migrate YouTube platform data
    youtube_trackings = execute("SELECT * FROM daily_view_trackings WHERE platform = 'youtube'")
    migrated_count = 0
    
    youtube_trackings.each do |tracking|
      # Check if we already have this data in youtube_daily_metrics
      existing = execute("
        SELECT id FROM youtube_daily_metrics 
        WHERE subscription_id = #{tracking['subscription_id']} 
        AND analytics_date = '#{tracking['tracked_date']}'
      ").first
      
      unless existing
        # Insert new record in youtube_daily_metrics
        execute("
          INSERT INTO youtube_daily_metrics (
            user_id, subscription_id, analytics_date, views, watch_time_hours, 
            subscribers, revenue, api_status, source, status, created_at, updated_at
          ) VALUES (
            (SELECT user_id FROM subscriptions WHERE id = #{tracking['subscription_id']}),
            #{tracking['subscription_id']},
            '#{tracking['tracked_date']}',
            #{tracking['total_views'] || 0},
            #{(tracking['total_views'] || 0).to_f * 4.0 / 60.0}, -- Estimate watch time
            #{tracking['total_subscribers'] || 0},
            #{tracking['estimated_revenue'] || 0},
            #{tracking['platform_metadata'] && tracking['platform_metadata'].include?('real_data') ? 1 : 2}, -- success or estimated
            'daily_tracking',
            'migrated',
            NOW(),
            NOW()
          )
        ")
        migrated_count += 1
      end
    end
    
    puts "✅ Migrated #{migrated_count} records from daily_view_trackings"
  end

  def migrate_youtube_view_snapshots
    puts "🔄 Migrating data from youtube_view_snapshots to youtube_daily_metrics..."
    
    snapshots = execute("SELECT * FROM youtube_view_snapshots")
    migrated_count = 0
    
    snapshots.each do |snapshot|
      # Get user's YouTube subscription
      subscription = execute("
        SELECT id FROM subscriptions 
        WHERE user_id = #{snapshot['user_id']} 
        AND platform = 'youtube' 
        AND active = true 
        LIMIT 1
      ").first
      
      next unless subscription
      
      # Check if we already have this data in youtube_daily_metrics
      existing = execute("
        SELECT id FROM youtube_daily_metrics 
        WHERE subscription_id = #{subscription['id']} 
        AND analytics_date = '#{snapshot['snapshot_date']}'
      ").first
      
      unless existing
        # Calculate daily view gain if possible
        previous_snapshot = execute("
          SELECT total_views FROM youtube_view_snapshots 
          WHERE user_id = #{snapshot['user_id']} 
          AND snapshot_date < '#{snapshot['snapshot_date']}'
          ORDER BY snapshot_date DESC 
          LIMIT 1
        ").first
        
        daily_gain = previous_snapshot ? 
          [snapshot['total_views'].to_i - previous_snapshot['total_views'].to_i, 0].max : 
          0
        
        # Insert new record in youtube_daily_metrics
        execute("
          INSERT INTO youtube_daily_metrics (
            user_id, subscription_id, analytics_date, views, watch_time_hours, 
            subscribers, revenue, api_status, source, status, created_at, updated_at
          ) VALUES (
            #{snapshot['user_id']},
            #{subscription['id']},
            '#{snapshot['snapshot_date']}',
            #{daily_gain},
            #{daily_gain.to_f * 4.0 / 60.0}, -- Estimate watch time
            0, -- No subscriber data in snapshots
            0, -- No revenue data in snapshots
            2, -- estimated status
            'view_snapshot',
            'migrated',
            NOW(),
            NOW()
          )
        ")
        migrated_count += 1
      end
    end
    
    puts "✅ Migrated #{migrated_count} records from youtube_view_snapshots"
  end
end