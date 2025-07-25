class RefreshYoutubeTokensJob
  include Sidekiq::Worker
  sidekiq_options queue: :default, retry: 3

  # Refresh YouTube OAuth tokens for all users with expiring tokens
  # Runs every 10 minutes via Sidekiq Scheduler
  def perform
    # Skip in demo mode - no real token refresh needed
    if demo_mode_active?
      Rails.logger.info "[YouTube::TokenRefresh] 🏃 Skipping token refresh in demo mode"
      return
    end

    # Check if required ENV variables are present
    unless youtube_credentials_available?
      Rails.logger.warn "[YouTube::TokenRefresh] ⚠️ Skipping - YouTube credentials not configured"
      return
    end

    Rails.logger.info "[YouTube::TokenRefresh] 🔄 Starting token refresh job"
    
    tokens_refreshed = 0
    tokens_failed = 0
    
    # Find YouTube subscriptions that need token refresh (expiring within 10 minutes)
    expiring_subscriptions = Subscription.active
                                        .where(platform: 'youtube')
                                        .where('expires_at IS NOT NULL AND expires_at < ?', 10.minutes.from_now)
    
    Rails.logger.info "[YouTube::TokenRefresh] Found #{expiring_subscriptions.count} subscriptions with expiring tokens"
    
    expiring_subscriptions.find_each do |subscription|
      begin
        user = subscription.user
        
        # Use the centralized token refresher service
        success = YoutubeTokenRefresherService.refresh!(user)
        
        if success
          tokens_refreshed += 1
          Rails.logger.info "[YouTube::TokenRefresh] ✅ Refreshed token for user ##{user.id}"
          
          # Reset failure counter on successful refresh
          if subscription.respond_to?(:token_refresh_failures)
            subscription.update_column(:token_refresh_failures, 0)
          end
        else
          tokens_failed += 1
          Rails.logger.warn "[YouTube::TokenRefresh] ❌ Failed to refresh token for user ##{user.id}"
          
          # Track failures and disable subscription after too many failures
          handle_token_refresh_failure(subscription)
        end
        
      rescue => e
        tokens_failed += 1
        Rails.logger.error "[YouTube::TokenRefresh] ❌ Error refreshing token for subscription ##{subscription.id}: #{e.message}"
        handle_token_refresh_failure(subscription)
      end
    end
    
    Rails.logger.info "[YouTube::TokenRefresh] ✅ Completed: #{tokens_refreshed} refreshed, #{tokens_failed} failed"
  end

  private

  def demo_mode_active?
    ENV['DEMO_MODE'] == 'true' || ENV['CREATORHUB_DEMO_MODE'] == 'true'
  end

  def youtube_credentials_available?
    client_id = ENV['YOUTUBE_CLIENT_ID'] || Rails.application.credentials.dig(:youtube, :client_id)
    client_secret = ENV['YOUTUBE_CLIENT_SECRET'] || Rails.application.credentials.dig(:youtube, :client_secret)
    
    client_id.present? && client_secret.present? && 
      !client_id.include?('placeholder') && !client_secret.include?('placeholder')
  end

  def handle_token_refresh_failure(subscription)
    return unless subscription.respond_to?(:token_refresh_failures)
    
    # Increment failure counter
    current_failures = subscription.token_refresh_failures.to_i + 1
    subscription.update_column(:token_refresh_failures, current_failures)
    
    # Disable subscription after 3 consecutive failures
    if current_failures >= 3
      subscription.update_columns(
        active: false,
        last_error: "Token refresh failed #{current_failures} times"
      )
      
      Rails.logger.warn "[YouTube::TokenRefresh] 🚫 Disabled subscription ##{subscription.id} after #{current_failures} failures"
      
      # TODO: Send user notification email about disconnected account
      # UserMailer.youtube_connection_lost(subscription.user).deliver_later
    end
  end
end 