class RefreshViewsBatchJob
  include Sidekiq::Worker
  sidekiq_options queue: :default, retry: 2

  BATCH_SIZE = 5
  JITTER_SECONDS = 30

  # Fetch YouTube analytics data for all active YouTube users in batches
  # Runs every 30 minutes via Sidekiq Scheduler
  def perform
    # Demo mode handling - use existing demo data
    if demo_mode_active?
      Rails.logger.info "[YouTube::BatchRefresh] 🏃 Skipping batch refresh in demo mode"
      return
    end

    # Check credentials availability
    unless youtube_credentials_available?
      Rails.logger.warn "[YouTube::BatchRefresh] ⚠️ Skipping - YouTube credentials not configured"
      return
    end

    Rails.logger.info "[YouTube::BatchRefresh] 🔄 Starting batch refresh job"
    
    # Get all active YouTube subscriptions, prioritizing those that haven't been synced recently
    subscriptions = Subscription.active
                                .where(platform: 'youtube')
                                .where.not(auth_token: [nil, ''])
                                .order('last_synced_at NULLS FIRST, updated_at ASC')
    
    if subscriptions.empty?
      Rails.logger.info "[YouTube::BatchRefresh] 📭 No active YouTube subscriptions found"
      return
    end

    Rails.logger.info "[YouTube::BatchRefresh] 📊 Processing #{subscriptions.count} YouTube subscriptions in batches of #{BATCH_SIZE}"
    
    processed_count = 0
    error_count = 0
    
    # Process subscriptions in batches to avoid overwhelming the API
    subscriptions.find_in_batches(batch_size: BATCH_SIZE).with_index do |batch, batch_index|
      batch.each_with_index do |subscription, index|
        begin
          # Skip users with expired tokens or recent failures
          if should_skip_subscription?(subscription)
            next
          end
          
          # Schedule individual fetch job with jitter to spread load
          delay = (batch_index * BATCH_SIZE + index) * JITTER_SECONDS
          FetchYoutubeAnalyticsJob.perform_in(delay.seconds, subscription.user_id)
          
          processed_count += 1
          Rails.logger.debug "[YouTube::BatchRefresh] 📤 Scheduled fetch for user ##{subscription.user_id} (delay: #{delay}s)"
          
        rescue => e
          error_count += 1
          Rails.logger.error "[YouTube::BatchRefresh] ❌ Error processing subscription ##{subscription.id}: #{e.message}"
        end
      end
      
      # Add delay between batches to respect rate limits
      sleep(2) if batch_index < (subscriptions.count / BATCH_SIZE) - 1
    end
    
    Rails.logger.info "[YouTube::BatchRefresh] ✅ Completed: scheduled #{processed_count} jobs, #{error_count} errors"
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

  def should_skip_subscription?(subscription)
    user = subscription.user
    
    # Skip if token is expired and refresh failed recently
    if subscription.token_expired?
      if subscription.respond_to?(:token_refresh_failures) && subscription.token_refresh_failures.to_i > 2
        Rails.logger.debug "[YouTube::BatchRefresh] ⏭️ Skipping user ##{user.id} - token expired with multiple failures"
        return true
      end
    end
    
    # Skip if user is on free plan and has high quota usage
    if subscription.respond_to?(:quota_high) && subscription.quota_high? && user.plan_name.to_s.downcase == 'free'
      Rails.logger.debug "[YouTube::BatchRefresh] ⏭️ Skipping user ##{user.id} - quota limit reached on free plan"
      return true
    end
    
    # Skip if recently synced (within last 25 minutes) to avoid duplicate work
    if subscription.respond_to?(:last_synced_at) && subscription.last_synced_at && subscription.last_synced_at > 25.minutes.ago
      Rails.logger.debug "[YouTube::BatchRefresh] ⏭️ Skipping user ##{user.id} - recently synced"
      return true
    end
    
    false
  end
end 