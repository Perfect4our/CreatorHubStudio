# YoutubeViewSnapshotJob - Production Ready with Quota Tracking
#
# Purpose: Create daily snapshots of YouTube channel statistics and generate
# estimated daily metrics for the dashboard.
#
# Key Features:
# - Uses new YoutubeChannelSnapshot model (not deleted YoutubeViewSnapshot)
# - Batch processing for efficiency (50 channels per API call)
# - Comprehensive quota tracking and safety limits
# - Generates YoutubeDailyMetric records from snapshot growth
# - Graceful error handling with retry logic
#
# Scheduling:
# - Runs twice daily (9 AM and 9 PM) via Sidekiq Scheduler
# - Can be triggered manually: YoutubeViewSnapshotJob.perform_async(user_id)
#
# Quota Usage:
# - ~1 quota unit per 50 subscriptions (batch API calls)
# - Safety limit: stops at 9,500 units (leaves 500 buffer from 10,000 daily limit)
# - Average: 8-16 quota units per day for typical workload
#
class YoutubeViewSnapshotJob
  include Sidekiq::Worker
  sidekiq_options queue: :default, retry: 2

  # YouTube API quota limits
  DAILY_QUOTA_LIMIT = 10_000
  SAFETY_QUOTA_THRESHOLD = 9_500  # Stop before hitting limit
  BATCH_SIZE = 50  # YouTube API allows up to 50 channels per request

  def perform(user_id = nil)
    Rails.logger.info "[YouTube::Snapshot] 🚀 Job started at #{Time.current}"
    
    # Check overall quota before starting
    quota_summary = YoutubeQuotaTracking.daily_summary
    total_used = quota_summary[:total][:used]
    
    if total_used >= SAFETY_QUOTA_THRESHOLD
      Rails.logger.error "[YouTube::Snapshot] 🚫 Daily quota threshold reached (#{total_used}/#{SAFETY_QUOTA_THRESHOLD}), skipping job"
      return
    end
    
    Rails.logger.info "[YouTube::Snapshot] 📊 Current quota usage: #{total_used}/#{DAILY_QUOTA_LIMIT} (#{quota_summary[:total][:percentage]}%)"
    
    if user_id
      process_single_user(user_id)
    else
      process_all_users
    end
    
    # Log final quota usage
    final_summary = YoutubeQuotaTracking.daily_summary
    Rails.logger.info "[YouTube::Snapshot] ✅ Job completed. Final quota: #{final_summary[:total][:used]}/#{DAILY_QUOTA_LIMIT} (#{final_summary[:total][:percentage]}%)"
  end

  private

  # ============================================================================
  # SINGLE USER PROCESSING
  # ============================================================================

  def process_single_user(user_id)
    user = User.find_by(id: user_id)
    unless user
      Rails.logger.warn "[YouTube::Snapshot] ❌ User ##{user_id} not found"
      return
    end

    Rails.logger.info "[YouTube::Snapshot] 🔄 Processing user ##{user_id}"
    
    # Check API credentials
    unless youtube_credentials_available?
      Rails.logger.warn "[YouTube::Snapshot] ⚠️ Skipping - YouTube credentials not configured"
      return
    end

    # Get user's active YouTube subscriptions
    subscriptions = user.subscriptions.active.where(platform: 'youtube')
    
    unless subscriptions.any?
      Rails.logger.debug "[YouTube::Snapshot] ⏭️ User ##{user_id} has no active YouTube subscriptions"
      return
    end

    # Process subscriptions
    process_subscription_batch(subscriptions.to_a)
  end

  # ============================================================================
  # ALL USERS PROCESSING
  # ============================================================================

  def process_all_users
    Rails.logger.info "[YouTube::Snapshot] 🌍 Processing all users with YouTube subscriptions"
    
    # Check API credentials
    unless youtube_credentials_available?
      Rails.logger.warn "[YouTube::Snapshot] ⚠️ Skipping - YouTube credentials not configured"
      return
    end

    # Get all active YouTube subscriptions
    all_subscriptions = Subscription.active.where(platform: 'youtube').includes(:user)
    
    unless all_subscriptions.any?
      Rails.logger.info "[YouTube::Snapshot] 📭 No active YouTube subscriptions found"
      return
    end

    Rails.logger.info "[YouTube::Snapshot] 📊 Found #{all_subscriptions.count} active YouTube subscriptions"

    # Initialize tracking variables
    total_subscriptions = all_subscriptions.count
    processed_count = 0
    failed_count = 0
    quota_used = 0
    snapshots_created = 0
    metrics_created = 0

    # Process subscriptions in batches of 50
    all_subscriptions.in_batches(of: BATCH_SIZE) do |batch|
      # Check quota before processing next batch
      current_quota = YoutubeQuotaTracking.current_usage('data_api')
      if current_quota >= SAFETY_QUOTA_THRESHOLD
        Rails.logger.warn "[YouTube::Snapshot] 🚫 Quota threshold reached (#{current_quota}/#{SAFETY_QUOTA_THRESHOLD}), stopping processing"
        break
      end

      # Check if we have enough quota for this batch (1 unit needed)
      unless YoutubeQuotaTracking.quota_available?('data_api', 1)
        Rails.logger.warn "[YouTube::Snapshot] 🚫 Insufficient quota for batch, stopping"
        break
      end

      Rails.logger.info "[YouTube::Snapshot] 📦 Processing batch of #{batch.size} subscriptions (#{processed_count + batch.size}/#{total_subscriptions})"
      
      begin
        # Process this batch
        batch_result = process_subscription_batch(batch.to_a)
        
        # Update counters
        processed_count += batch.size
        quota_used += batch_result[:quota_used]
        snapshots_created += batch_result[:snapshots_created]
        metrics_created += batch_result[:metrics_created]
        failed_count += batch_result[:failed_count]
        
        Rails.logger.info "[YouTube::Snapshot] 📊 Batch complete: #{batch_result[:snapshots_created]} snapshots, #{batch_result[:metrics_created]} metrics, #{batch_result[:quota_used]} quota used"
        
      rescue => e
        Rails.logger.error "[YouTube::Snapshot] ❌ Batch processing error: #{e.message}"
        Rails.logger.error "[YouTube::Snapshot] 🔍 Backtrace: #{e.backtrace.first(3).join('\n')}"
        failed_count += batch.size
      end
    end

    # Final summary
    Rails.logger.info "[YouTube::Snapshot] " + "=" * 60
    Rails.logger.info "[YouTube::Snapshot] 🎉 SUMMARY"
    Rails.logger.info "[YouTube::Snapshot] Total subscriptions: #{total_subscriptions}"
    Rails.logger.info "[YouTube::Snapshot] Processed successfully: #{processed_count - failed_count}"
    Rails.logger.info "[YouTube::Snapshot] Failed: #{failed_count}"
    Rails.logger.info "[YouTube::Snapshot] Snapshots created: #{snapshots_created}"
    Rails.logger.info "[YouTube::Snapshot] Daily metrics created: #{metrics_created}"
    Rails.logger.info "[YouTube::Snapshot] Total quota used this run: #{quota_used}"
    Rails.logger.info "[YouTube::Snapshot] " + "=" * 60
  end

  # ============================================================================
  # BATCH PROCESSING CORE LOGIC
  # ============================================================================

  def process_subscription_batch(subscriptions)
    result = {
      quota_used: 0,
      snapshots_created: 0,
      metrics_created: 0,
      failed_count: 0,
      failed_subscriptions: []
    }

    return result if subscriptions.empty?

    Rails.logger.info "[YouTube::Snapshot::Batch] 🔄 Creating snapshots for #{subscriptions.size} subscriptions"

    # Step 1: Create snapshots in one batched API call (tracks quota internally)
    snapshots = ChannelSnapshotService.create_batch_snapshots(subscriptions)
    result[:snapshots_created] = snapshots.length
    result[:quota_used] += 1  # Batch call costs 1 quota unit (tracked in service)

    Rails.logger.info "[YouTube::Snapshot::Batch] ✅ Created #{snapshots.length} snapshots (1 quota unit)"

    # Step 2: Calculate daily growth and create metrics for each subscription
    subscriptions.each do |subscription|
      begin
        # Check if we have a snapshot for this subscription
        snapshot = snapshots.find { |s| s.subscription_id == subscription.id }
        
        unless snapshot
          Rails.logger.debug "[YouTube::Snapshot::Batch] ⏭️ No snapshot for subscription #{subscription.id}, skipping growth calculation"
          next
        end

        # Calculate daily growth (no API call, uses existing snapshots)
        growth = ChannelSnapshotService.calculate_daily_growth(subscription)
        
        unless growth
          Rails.logger.debug "[YouTube::Snapshot::Batch] ⏭️ No growth data for subscription #{subscription.id} (missing previous snapshot)"
          next
        end
        
        # Create/update daily metric (no API call, database only)
        metric = ChannelSnapshotService.create_or_update_daily_metric(subscription, growth)
        
        if metric
          result[:metrics_created] += 1
          Rails.logger.debug "[YouTube::Snapshot::Batch] ✅ Created metric for #{subscription.account_name}: +#{growth[:views_gained]} views"
        end
        
      rescue => e
        result[:failed_count] += 1
        result[:failed_subscriptions] << subscription.id
        Rails.logger.error "[YouTube::Snapshot::Batch] ❌ Error processing subscription #{subscription.id}: #{e.message}"
      end
    end

    Rails.logger.info "[YouTube::Snapshot::Batch] 📊 Batch results: #{result[:snapshots_created]} snapshots, #{result[:metrics_created]} metrics, #{result[:failed_count]} failures"

    result
  end

  # ============================================================================
  # UTILITY METHODS
  # ============================================================================

  def youtube_credentials_available?
    api_key = ENV['YOUTUBE_API_KEY'] || Rails.application.credentials.dig(:youtube, :api_key)
    
    api_key.present? && !api_key.include?('placeholder')
  end
end 
