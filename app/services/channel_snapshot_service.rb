# ChannelSnapshotService
#
# Purpose: Centralized service for creating YouTube channel snapshots and calculating
# daily growth metrics from cumulative data.
#
# This service bridges the gap between YouTube's cumulative statistics API and our
# daily metrics system. It:
# - Fetches cumulative channel statistics from YouTube Data API v3
# - Stores point-in-time snapshots in youtube_channel_snapshots table
# - Calculates daily growth by comparing consecutive snapshots
# - Converts growth data into youtube_daily_metrics records for charts/analytics
#
# Key Benefits:
# - Efficient batch processing (1 API call for up to 50 channels)
# - Quota-conscious operations (uses public Data API, not Analytics API)
# - Handles missing data gracefully
# - Provides clear audit trail via snapshots
#
# Usage Examples:
#   # Single subscription
#   snapshot = ChannelSnapshotService.create_snapshot_for_subscription(subscription)
#
#   # Batch processing (efficient!)
#   subscriptions = user.subscriptions.active.where(platform: 'youtube')
#   snapshots = ChannelSnapshotService.create_batch_snapshots(subscriptions)
#
#   # Calculate daily growth
#   growth = ChannelSnapshotService.calculate_daily_growth(subscription)
#
#   # Convert growth to daily metric
#   metric = ChannelSnapshotService.create_or_update_daily_metric(subscription, growth)
#
class ChannelSnapshotService
  # Maximum channels per API request (YouTube limit)
  MAX_BATCH_SIZE = 50
  
  # ============================================================================
  # SNAPSHOT CREATION
  # ============================================================================
  
  # Create a snapshot for a single subscription
  # Uses YouTube Data API v3 to fetch current cumulative statistics
  #
  # Args:
  #   subscription (Subscription): Active YouTube subscription
  #
  # Returns:
  #   YoutubeChannelSnapshot: Created snapshot, or nil if failed
  #
  # Quota Cost: 1 unit
  #
  # Example:
  #   snapshot = ChannelSnapshotService.create_snapshot_for_subscription(subscription)
  #   if snapshot
  #     puts "Captured #{snapshot.cumulative_views} views"
  #   end
  def self.create_snapshot_for_subscription(subscription)
    # Validate subscription
    unless subscription&.platform == 'youtube' && subscription.active?
      Rails.logger.warn "[ChannelSnapshot] Invalid subscription: must be active YouTube subscription"
      return nil
    end
    
    unless subscription.channel_id.present?
      Rails.logger.error "[ChannelSnapshot] Subscription #{subscription.id} missing channel_id"
      return nil
    end
    
    Rails.logger.info "[ChannelSnapshot] 📸 Creating snapshot for subscription #{subscription.id} (#{subscription.account_name})"
    
    begin
      # Check quota before making API call
      unless YoutubeQuotaTracking.quota_available?('data_api', 1)
        Rails.logger.error "[ChannelSnapshot] 🚫 Insufficient quota for API call"
        return nil
      end
      
      # Fetch stats from YouTube using the subscription's service instance (1 quota unit)
      service = YoutubeService.new(subscription)
      stats = service.get_public_stats
      
      # Track quota usage
      YoutubeQuotaTracking.increment_usage('data_api', 1)
      
      unless stats && stats[:total_views]
        Rails.logger.warn "[ChannelSnapshot] No stats returned for subscription #{subscription.id}"
        return nil
      end
      
      # Create snapshot record
      snapshot = YoutubeChannelSnapshot.create!(
        user: subscription.user,
        subscription: subscription,
        channel_id: subscription.channel_id,
        cumulative_views: stats[:total_views],
        cumulative_subscribers: stats[:total_subscribers],
        video_count: stats[:video_count],
        snapshot_at: Time.current,
        source: 'data_api'
      )
      
      Rails.logger.info "[ChannelSnapshot] ✅ Created snapshot #{snapshot.id}: #{snapshot.cumulative_views} views, #{snapshot.cumulative_subscribers} subscribers"
      snapshot
      
    rescue ActiveRecord::RecordInvalid => e
      Rails.logger.error "[ChannelSnapshot] ❌ Failed to save snapshot for subscription #{subscription.id}: #{e.message}"
      nil
      
    rescue => e
      Rails.logger.error "[ChannelSnapshot] ❌ Error creating snapshot for subscription #{subscription.id}: #{e.class.name} - #{e.message}"
      Rails.logger.error "[ChannelSnapshot] 🔍 Backtrace: #{e.backtrace.first(3).join('\n')}"
      nil
    end
  end
  
  # Create snapshots for multiple subscriptions in a single batched API call
  # This is MUCH more efficient than calling create_snapshot_for_subscription individually
  #
  # Args:
  #   subscriptions (Array<Subscription>): Array of active YouTube subscriptions (max 50)
  #
  # Returns:
  #   Array<YoutubeChannelSnapshot>: Array of successfully created snapshots
  #
  # Quota Cost: 1 unit (total, regardless of number of subscriptions up to 50)
  #
  # Example:
  #   subscriptions = user.subscriptions.active.where(platform: 'youtube').limit(50)
  #   snapshots = ChannelSnapshotService.create_batch_snapshots(subscriptions)
  #   puts "Created #{snapshots.length} snapshots using only 1 quota unit!"
  def self.create_batch_snapshots(subscriptions)
    # Validate input
    subscriptions = Array(subscriptions)
    
    if subscriptions.empty?
      Rails.logger.warn "[ChannelSnapshot::Batch] No subscriptions provided"
      return []
    end
    
    # Filter to valid YouTube subscriptions
    valid_subscriptions = subscriptions.select do |sub|
      sub.platform == 'youtube' && sub.active? && sub.channel_id.present?
    end
    
    if valid_subscriptions.empty?
      Rails.logger.warn "[ChannelSnapshot::Batch] No valid YouTube subscriptions found"
      return []
    end
    
    # Enforce batch size limit
    if valid_subscriptions.length > MAX_BATCH_SIZE
      Rails.logger.warn "[ChannelSnapshot::Batch] Too many subscriptions (#{valid_subscriptions.length}), limiting to #{MAX_BATCH_SIZE}"
      valid_subscriptions = valid_subscriptions.first(MAX_BATCH_SIZE)
    end
    
    Rails.logger.info "[ChannelSnapshot::Batch] 🔄 Creating snapshots for #{valid_subscriptions.length} subscriptions in ONE API call"
    
    # Get API key
    api_key = ENV['YOUTUBE_API_KEY'] || Rails.application.credentials.dig(:youtube, :api_key)
    unless api_key.present?
      Rails.logger.error "[ChannelSnapshot::Batch] YouTube API key not configured"
      return []
    end
    
    # Extract channel IDs
    channel_ids = valid_subscriptions.map(&:channel_id)
    
    # Check quota before making API call
    unless YoutubeQuotaTracking.quota_available?('data_api', 1)
      Rails.logger.error "[ChannelSnapshot::Batch] 🚫 Insufficient quota for batch API call"
      return []
    end
    
    # Make single batched API call (1 quota unit for up to 50 channels)
    batch_stats = YoutubeService.get_batch_public_stats(channel_ids, api_key)
    
    # Track quota usage (1 unit for batch call)
    YoutubeQuotaTracking.increment_usage('data_api', 1)
    Rails.logger.info "[ChannelSnapshot::Batch] 📊 Quota used: 1 unit. Remaining: #{YoutubeQuotaTracking.quota_remaining('data_api')}"
    
    if batch_stats.empty?
      Rails.logger.warn "[ChannelSnapshot::Batch] Batch API call returned no data"
      return []
    end
    
    # Create snapshots for each subscription
    created_snapshots = []
    snapshot_time = Time.current
    
    valid_subscriptions.each do |subscription|
      begin
        stats = batch_stats[subscription.channel_id]
        
        unless stats
          Rails.logger.warn "[ChannelSnapshot::Batch] No stats returned for channel #{subscription.channel_id} (subscription #{subscription.id})"
          next
        end
        
        snapshot = YoutubeChannelSnapshot.create!(
          user: subscription.user,
          subscription: subscription,
          channel_id: subscription.channel_id,
          cumulative_views: stats[:total_views],
          cumulative_subscribers: stats[:subscribers],
          video_count: stats[:video_count],
          snapshot_at: snapshot_time,
          source: 'data_api'
        )
        
        created_snapshots << snapshot
        Rails.logger.debug "[ChannelSnapshot::Batch] ✅ Created snapshot for #{subscription.account_name}: #{stats[:total_views]} views"
        
      rescue ActiveRecord::RecordInvalid => e
        Rails.logger.error "[ChannelSnapshot::Batch] Failed to save snapshot for subscription #{subscription.id}: #{e.message}"
        
      rescue => e
        Rails.logger.error "[ChannelSnapshot::Batch] Error creating snapshot for subscription #{subscription.id}: #{e.message}"
      end
    end
    
    Rails.logger.info "[ChannelSnapshot::Batch] ✅ Successfully created #{created_snapshots.length}/#{valid_subscriptions.length} snapshots (1 quota unit used)"
    
    created_snapshots
  end
  
  # ============================================================================
  # GROWTH CALCULATION
  # ============================================================================
  
  # Calculate daily growth metrics by comparing today's snapshot with yesterday's
  #
  # Args:
  #   subscription (Subscription): YouTube subscription to analyze
  #   date (Date): Date to calculate growth for (default: today)
  #
  # Returns:
  #   Hash: Growth metrics, or nil if snapshots missing
  #   {
  #     date: Date,
  #     views_gained: Integer,
  #     subscribers_gained: Integer,
  #     videos_added: Integer,
  #     percentage_growth: Float,
  #     valid: Boolean
  #   }
  #
  # Example:
  #   growth = ChannelSnapshotService.calculate_daily_growth(subscription)
  #   if growth
  #     puts "Views gained today: #{growth[:views_gained]}"
  #     puts "Growth rate: #{growth[:percentage_growth]}%"
  #   end
  def self.calculate_daily_growth(subscription, date = Date.current)
    unless subscription&.platform == 'youtube'
      Rails.logger.warn "[ChannelSnapshot::Growth] Invalid subscription"
      return nil
    end
    
    Rails.logger.info "[ChannelSnapshot::Growth] 📊 Calculating growth for subscription #{subscription.id} on #{date}"
    
    # Find snapshots for target date and previous day
    today_snapshot = YoutubeChannelSnapshot
                      .for_subscription(subscription.id)
                      .for_day(date)
                      .recent
                      .first
    
    yesterday_snapshot = YoutubeChannelSnapshot
                          .for_subscription(subscription.id)
                          .for_day(date - 1.day)
                          .recent
                          .first
    
    # Check if we have both snapshots
    unless today_snapshot && yesterday_snapshot
      missing = []
      missing << "today (#{date})" unless today_snapshot
      missing << "yesterday (#{date - 1.day})" unless yesterday_snapshot
      
      Rails.logger.warn "[ChannelSnapshot::Growth] Missing snapshots for subscription #{subscription.id}: #{missing.join(', ')}"
      return nil
    end
    
    # Use the model's calculation method
    growth_data = today_snapshot.calculate_daily_growth_from(yesterday_snapshot)
    
    unless growth_data[:valid]
      Rails.logger.warn "[ChannelSnapshot::Growth] Invalid growth calculation: #{growth_data[:error]}"
      return nil
    end
    
    # Calculate percentage growth
    previous_views = yesterday_snapshot.cumulative_views
    percentage_growth = if previous_views > 0 && growth_data[:views_gained]
                         ((growth_data[:views_gained].to_f / previous_views) * 100).round(2)
                       else
                         0.0
                       end
    
    result = {
      date: date,
      views_gained: growth_data[:views_gained],
      subscribers_gained: growth_data[:subscribers_gained],
      videos_added: growth_data[:videos_added],
      percentage_growth: percentage_growth,
      daily_view_rate: growth_data[:daily_view_rate],
      valid: true
    }
    
    Rails.logger.info "[ChannelSnapshot::Growth] ✅ Growth calculated: +#{result[:views_gained]} views (+#{result[:percentage_growth]}%)"
    
    result
  end
  
  # ============================================================================
  # DAILY METRIC CONVERSION
  # ============================================================================
  
  # Convert growth data into a YoutubeDailyMetric record
  # This bridges snapshots (cumulative) with daily metrics (deltas) for charts
  #
  # Args:
  #   subscription (Subscription): YouTube subscription
  #   growth_data (Hash): Growth data from calculate_daily_growth
  #
  # Returns:
  #   YoutubeDailyMetric: Created or updated metric record, or nil if failed
  #
  # Example:
  #   growth = ChannelSnapshotService.calculate_daily_growth(subscription)
  #   metric = ChannelSnapshotService.create_or_update_daily_metric(subscription, growth)
  def self.create_or_update_daily_metric(subscription, growth_data)
    unless growth_data && growth_data[:valid]
      Rails.logger.warn "[ChannelSnapshot::Metric] Invalid growth data provided"
      return nil
    end
    
    unless subscription&.user
      Rails.logger.error "[ChannelSnapshot::Metric] Subscription missing user association"
      return nil
    end
    
    date = growth_data[:date]
    Rails.logger.info "[ChannelSnapshot::Metric] 💾 Creating/updating daily metric for subscription #{subscription.id} on #{date}"
    
    begin
      # Estimate watch time and revenue based on views
      views_gained = growth_data[:views_gained] || 0
      estimated_watch_time_hours = (views_gained * 4.0 / 60.0).round(2) # Assume 4 min avg watch time
      estimated_revenue = (views_gained * 0.002).round(4) # Rough $2 CPM estimate
      
      # Use safe_upsert to handle potential duplicate records
      attributes = {
        user_id: subscription.user_id,
        subscription_id: subscription.id,
        analytics_date: date,
        views: views_gained,
        watch_time_hours: estimated_watch_time_hours,
        watch_time_minutes: (views_gained * 4.0).round(2),
        subscribers: growth_data[:subscribers_gained] || 0,
        revenue: estimated_revenue,
        api_status: 'estimated',
        source: 'data_api',
        error_message: nil,
        created_at: Time.current,
        updated_at: Time.current
      }
      
      YoutubeDailyMetric.safe_upsert(attributes)
      
      # Fetch the created/updated record
      metric = YoutubeDailyMetric.find_by(
        subscription_id: subscription.id,
        analytics_date: date
      )
      
      if metric
        Rails.logger.info "[ChannelSnapshot::Metric] ✅ Created/updated metric: #{views_gained} views, #{growth_data[:subscribers_gained]} subscribers"
      else
        Rails.logger.warn "[ChannelSnapshot::Metric] ⚠️ Metric created but not found in database"
      end
      
      metric
      
    rescue => e
      Rails.logger.error "[ChannelSnapshot::Metric] ❌ Error creating daily metric: #{e.class.name} - #{e.message}"
      Rails.logger.error "[ChannelSnapshot::Metric] 🔍 Backtrace: #{e.backtrace.first(3).join('\n')}"
      nil
    end
  end
  
  # ============================================================================
  # UTILITY METHODS
  # ============================================================================
  
  # Check if a subscription has recent snapshots
  # Returns: Boolean
  #
  # Example:
  #   if ChannelSnapshotService.has_recent_snapshot?(subscription)
  #     puts "Data is fresh"
  #   end
  def self.has_recent_snapshot?(subscription, threshold: 6.hours)
    return false unless subscription
    
    latest = subscription.latest_snapshot
    latest&.fresh?(threshold: threshold) || false
  end
  
  # Get the number of days with valid snapshots for a subscription
  # Returns: Integer
  #
  # Example:
  #   days = ChannelSnapshotService.snapshot_coverage(subscription)
  #   puts "Have #{days} days of snapshot history"
  def self.snapshot_coverage(subscription, period_days: 28)
    return 0 unless subscription
    
    start_date = period_days.days.ago.to_date
    end_date = Date.current
    
    snapshots = YoutubeChannelSnapshot
                 .for_subscription(subscription.id)
                 .for_date_range(start_date, end_date)
                 .select(:snapshot_at)
    
    # Count unique dates
    snapshots.map { |s| s.snapshot_at.to_date }.uniq.length
  end
  
  # Clean up old snapshots (keep last 90 days only)
  # Returns: Integer (number of deleted snapshots)
  #
  # Example:
  #   deleted = ChannelSnapshotService.cleanup_old_snapshots
  #   puts "Deleted #{deleted} old snapshots"
  def self.cleanup_old_snapshots(keep_days: 90)
    cutoff_date = keep_days.days.ago
    
    old_snapshots = YoutubeChannelSnapshot.where('snapshot_at < ?', cutoff_date)
    count = old_snapshots.count
    
    if count > 0
      Rails.logger.info "[ChannelSnapshot::Cleanup] 🧹 Deleting #{count} snapshots older than #{keep_days} days"
      old_snapshots.delete_all
      Rails.logger.info "[ChannelSnapshot::Cleanup] ✅ Cleanup complete"
    else
      Rails.logger.info "[ChannelSnapshot::Cleanup] No old snapshots to delete"
    end
    
    count
  end
end

