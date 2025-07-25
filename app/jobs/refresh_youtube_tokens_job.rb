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
        result = YoutubeTokenRefresherService.refresh!(user)
        
        if result[:success]
          tokens_refreshed += 1
          Rails.logger.info "[YouTube::TokenRefresh] ✅ Refreshed token for user ##{user.id}"
          
          # Reset failure counter on successful refresh
          subscription.update_column(:token_refresh_failures, 0)
        else
          tokens_failed += 1
          error_type = result[:error]
          is_recoverable = result[:recoverable] != false  # Default to recoverable if not specified
          
          Rails.logger.warn "[YouTube::TokenRefresh] ❌ Failed to refresh token for user ##{user.id}: #{result[:message]}"
          
          # Handle unrecoverable errors immediately
          if !is_recoverable
            handle_unrecoverable_token_error(subscription, result)
          else
            # Handle recoverable errors with retry logic
            handle_recoverable_token_error(subscription, result)
          end
        end
        
      rescue => e
        tokens_failed += 1
        Rails.logger.error "[YouTube::TokenRefresh] ❌ Error refreshing token for subscription ##{subscription.id}: #{e.message}"
        handle_recoverable_token_error(subscription, { 
          error: 'exception', 
          message: e.message,
          recoverable: true 
        })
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

  # Handle unrecoverable errors (like invalid_grant) - disable immediately
  def handle_unrecoverable_token_error(subscription, error_result)
    Rails.logger.warn "[YouTube::TokenRefresh] 🚫 Unrecoverable error for subscription ##{subscription.id}: #{error_result[:error]}"
    
    # Disable subscription immediately for unrecoverable errors
    subscription.update_columns(
      active: false,
      last_error: "#{error_result[:error]}: #{error_result[:message]}",
      token_refresh_failures: (subscription.token_refresh_failures || 0) + 1
    )
    
    Rails.logger.warn "[YouTube::TokenRefresh] 🚫 Disabled subscription ##{subscription.id} due to unrecoverable error: #{error_result[:error]}"
    
    # TODO: Send user notification email about needing to reconnect
    # UserMailer.youtube_reconnection_required(subscription.user, error_result[:message]).deliver_later
  end

  # Handle recoverable errors - use retry logic
  def handle_recoverable_token_error(subscription, error_result)
    # Increment failure counter
    current_failures = subscription.token_refresh_failures.to_i + 1
    subscription.update_columns(
      token_refresh_failures: current_failures,
      last_error: "#{error_result[:error]}: #{error_result[:message]}"
    )
    
    Rails.logger.info "[YouTube::TokenRefresh] ⚠️ Recoverable error for subscription ##{subscription.id} (attempt #{current_failures}/5): #{error_result[:message]}"
    
    # Disable subscription after 5 consecutive recoverable failures
    if current_failures >= 5
      subscription.update_columns(
        active: false,
        last_error: "Token refresh failed #{current_failures} times (recoverable errors)"
      )
      
      Rails.logger.warn "[YouTube::TokenRefresh] 🚫 Disabled subscription ##{subscription.id} after #{current_failures} recoverable failures"
      
      # TODO: Send user notification email about connection issues
      # UserMailer.youtube_connection_issues(subscription.user).deliver_later
    end
  end
end 