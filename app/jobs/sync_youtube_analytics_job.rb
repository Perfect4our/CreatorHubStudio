class SyncYoutubeAnalyticsJob
  include Sidekiq::Worker
  sidekiq_options queue: :default, retry: 3

  MAX_API_CALLS_PER_RUN = 5000
  QUOTA_LIMIT_THRESHOLD = 80 # Percentage

  # Sync YouTube analytics data for all active users
  # Runs hourly via Sidekiq Scheduler
  def perform
    start_time = Time.current
    
    Rails.logger.info "[YouTube::Sync] 🔄 Starting hourly analytics sync job"
    
    # Demo mode handling
    if demo_mode_active?
      Rails.logger.info "[YouTube::Sync] 🏃 Demo mode active - using stub data"
      sync_demo_analytics
      return
    end

    # Check credentials availability
    unless youtube_credentials_available?
      Rails.logger.warn "[YouTube::Sync] ⚠️ Skipping - YouTube credentials not configured"
      return
    end

    api_calls_used = 0
    users_processed = 0
    users_skipped = 0
    errors_encountered = 0

    # Get all active YouTube subscriptions
    subscriptions = Subscription.active
                                .where(platform: 'youtube')
                                .where.not(auth_token: [nil, ''])
                                .includes(:user)

    Rails.logger.info "[YouTube::Sync] 📊 Found #{subscriptions.count} active YouTube subscriptions"

    subscriptions.find_each(batch_size: 100) do |subscription|
      user = subscription.user
      
      # Skip users who have reached quota limits (especially free plan users)
      if should_skip_user_for_quota?(subscription)
        users_skipped += 1
        next
      end

      # Stop processing if we're approaching API limits
      if api_calls_used >= MAX_API_CALLS_PER_RUN
        Rails.logger.warn "[YouTube::Sync] 🚫 Stopping - reached max API calls limit (#{MAX_API_CALLS_PER_RUN})"
        break
      end

      begin
        # Ensure token is fresh before making API calls
        unless YoutubeAuth.ensure_fresh_token(user)
          Rails.logger.warn "[YouTube::Sync] ⏭️ Skipping user ##{user.id} - token refresh failed"
          users_skipped += 1
          next
        end

        # Process each YouTube subscription separately
        subscriptions = user.subscriptions.active.where(platform: 'youtube')
        user_total_metrics = 0
        user_total_missing = 0
        user_api_calls = 0
        
        subscriptions.each do |subscription|
          Rails.logger.info "[YouTube::Sync] Processing subscription ##{subscription.id} (#{subscription.account_name}) for user ##{user.id}"
          
          # Use the daily metrics service to get last 28 days for this channel
          service = YoutubeDailyMetricsService.new(user, subscription)
          before_calls = estimate_api_calls_used(service)
          
          metrics = service.get_last_28_days
          
          after_calls = estimate_api_calls_used(service)
          api_calls_increment = after_calls - before_calls
          user_api_calls += api_calls_increment

          # Count missing data for logging
          missing_metrics = metrics.select { |m| m.api_status != 'success' }
          user_total_metrics += metrics.count
          user_total_missing += missing_metrics.count
          
          Rails.logger.info "[YouTube::Sync] ✅ Subscription ##{subscription.id}: #{metrics.count} metrics, #{missing_metrics.count} missing, #{api_calls_increment} API calls"
        end
        
        api_calls_used += user_api_calls
        Rails.logger.info "[YouTube::Sync] ✅ User ##{user.id}: #{user_total_metrics} total metrics across #{subscriptions.count} channels, #{user_total_missing} missing, #{user_api_calls} API calls"

        # Detect spikes if we have updated data
        if user_total_missing < user_total_metrics
          begin
            YoutubeSpikeDetectorService.new(user).detect_spikes!
          rescue => e
            Rails.logger.warn "[YouTube::Sync] ⚠️ Spike detection failed for user ##{user.id}: #{e.message}"
          end
        end

        # Update subscription sync timestamp
        if subscription.respond_to?(:last_synced_at)
          subscription.update_column(:last_synced_at, Time.current)
        end

        users_processed += 1

      rescue Google::Apis::RateLimitError => e
        Rails.logger.warn "[YouTube::Sync] 🚫 Quota exhausted for user ##{user.id}: #{e.message}"
        mark_subscription_quota_high(subscription)
        break # Stop processing to respect quota
        
      rescue Google::Apis::ClientError => e
        errors_encountered += 1
        Rails.logger.error "[YouTube::Sync] ❌ Client error for user ##{user.id}: #{e.message}"
        
      rescue Google::Apis::ServerError, Timeout::Error, Net::OpenTimeout => e
        errors_encountered += 1
        Rails.logger.warn "[YouTube::Sync] ⚠️ Temporary error for user ##{user.id}: #{e.message}"
        # Let Sidekiq handle retry for these errors
        raise e if errors_encountered > 5 # Fail job if too many server errors
        
      rescue => e
        errors_encountered += 1
        Rails.logger.error "[YouTube::Sync] ❌ Unexpected error for user ##{user.id}: #{e.message}"
      end
    end

    duration = Time.current - start_time
    Rails.logger.info "[YouTube::Sync] ✅ Completed in #{duration.round(2)}s: #{users_processed} processed, #{users_skipped} skipped, #{errors_encountered} errors, #{api_calls_used} API calls"
  end

  private

  def demo_mode_active?
    ENV['DEMO_MODE'] == 'true' || ENV['CREATORHUB_DEMO_MODE'] == 'true'
  end

  def youtube_credentials_available?
    api_key = ENV['YOUTUBE_API_KEY'] || Rails.application.credentials.dig(:youtube, :api_key)
    client_id = ENV['YOUTUBE_CLIENT_ID'] || Rails.application.credentials.dig(:youtube, :client_id)
    client_secret = ENV['YOUTUBE_CLIENT_SECRET'] || Rails.application.credentials.dig(:youtube, :client_secret)
    
    [api_key, client_id, client_secret].all?(&:present?) &&
      [api_key, client_id, client_secret].none? { |cred| cred.include?('placeholder') }
  end

  def should_skip_user_for_quota?(subscription)
    user = subscription.user
    
    # Skip if subscription is marked as having high quota usage and user is on free plan
    if subscription.respond_to?(:quota_high) && subscription.quota_high? && user.plan_name.to_s.downcase == 'free'
      return true
    end
    
    # Skip if token refresh has failed recently
    if subscription.respond_to?(:token_refresh_failures) && subscription.token_refresh_failures.to_i > 2
      return true
    end
    
    false
  end

  def estimate_api_calls_used(service)
    # Rough estimate: each day of missing data = 1 API call
    # This is a conservative estimate for quota tracking
    0 # For now, return 0 as we don't have exact tracking
  end

  def mark_subscription_quota_high(subscription)
    if subscription.respond_to?(:quota_high)
      subscription.update_column(:quota_high, true)
    end
  end

  def sync_demo_analytics
    # For demo mode, we'll refresh any existing demo data
    Rails.logger.info "[YouTube::Sync] 🎭 Syncing demo analytics data"
    
    # Find demo users (or create minimal demo metrics if none exist)
    demo_users = User.joins(:subscriptions)
                     .where(subscriptions: { platform: 'youtube', active: true })
                     .limit(5) # Process a few demo users
    
    demo_users.each do |user|
      begin
        # Create some realistic demo metrics for the last few days
        end_date = Date.yesterday
        start_date = end_date - 6.days
        
        (start_date..end_date).each do |date|
          # Create demo metrics with realistic growth patterns
          base_views = 1000 + (date - start_date).to_i * 50 + rand(-100..200)
          
          YoutubeDailyMetric.safe_upsert({
            user_id: user.id,
            subscription_id: nil, # Demo data - no specific subscription
            analytics_date: date,
            views: base_views,
            watch_time_hours: base_views * 0.1,
            subscribers: 500 + rand(-5..10),
            revenue: base_views * 0.002,
            api_status: 'success',
            error_message: nil,
            created_at: Time.current,
            updated_at: Time.current
          })
        end
        
        Rails.logger.info "[YouTube::Sync] 🎭 Updated demo metrics for user ##{user.id}"
        
      rescue => e
        Rails.logger.error "[YouTube::Sync] ❌ Error creating demo metrics for user ##{user.id}: #{e.message}"
      end
    end
  end
end 