class RefreshYoutubeTokensJob
  include Sidekiq::Worker
  sidekiq_options queue: :default, retry: 5

  # Constants for exponential backoff retry logic
  REFRESH_THRESHOLD = 10.minutes
  MAX_RETRY_ATTEMPTS = 3
  BASE_RETRY_DELAY = 30.seconds

  # Refresh YouTube OAuth tokens for all users with expiring tokens
  # Runs every 10 minutes via Sidekiq Scheduler
  def perform

    # Check if required ENV variables are present
    unless youtube_credentials_available?
      Rails.logger.warn "[YouTube::TokenRefresh] ⚠️ Skipping - YouTube credentials not configured"
      return
    end

    # V2 PATH: Use YoutubeAccount when feature flag is enabled
    if defined?(OAUTH_V2_PIPELINE) && OAUTH_V2_PIPELINE
      return perform_v2
    end

    start_time = Time.current
    Rails.logger.info "[YouTube::TokenRefresh] 🔄 Starting proactive token refresh job"
    
    tokens_refreshed = 0
    tokens_failed = 0
    tokens_skipped = 0
    user_ids_to_notify = []
    
    # Find YouTube subscriptions that need token refresh (expiring within 10 minutes)
    # Also include those that have failed recently but might be recoverable
    expiring_subscriptions = Subscription.active
                                        .where(platform: 'youtube')
                                        .where(
                                          '(expires_at IS NOT NULL AND expires_at < ?) OR ' \
                                          '(token_refresh_failures > 0 AND token_refresh_failures < ? AND updated_at < ?)',
                                          REFRESH_THRESHOLD.from_now,
                                          MAX_RETRY_ATTEMPTS,
                                          1.hour.ago
                                        )
    
    Rails.logger.info "[YouTube::TokenRefresh] 📊 Found #{expiring_subscriptions.count} subscriptions needing token refresh"
    
    expiring_subscriptions.find_each do |subscription|
      begin
        user = subscription.user
        current_failures = subscription.token_refresh_failures.to_i
        
        # Skip if we've already reached max retry attempts
        if current_failures >= MAX_RETRY_ATTEMPTS
          tokens_skipped += 1
          Rails.logger.debug "[YouTube::TokenRefresh] ⏭️ Skipping subscription ##{subscription.id} - max retry attempts reached"
          next
        end
        
        # Calculate exponential backoff delay for failed attempts
        if current_failures > 0
          required_delay = BASE_RETRY_DELAY * (2 ** (current_failures - 1))
          next_retry_time = subscription.updated_at + required_delay
          
          if Time.current < next_retry_time
            tokens_skipped += 1
            Rails.logger.debug "[YouTube::TokenRefresh] ⏱️ Skipping subscription ##{subscription.id} - retry delay not met (next: #{next_retry_time})"
            next
          end
          
          Rails.logger.info "[YouTube::TokenRefresh] 🔄 Retrying subscription ##{subscription.id} after #{required_delay.to_i}s delay (attempt #{current_failures + 1}/#{MAX_RETRY_ATTEMPTS})"
        end
        
        # Add user to notification list
        user_ids_to_notify << user.id unless user_ids_to_notify.include?(user.id)
        
        # Broadcast job started for this user
        DataSyncChannel.broadcast_job_started(user.id, 'refresh_tokens')
        
        # Use the centralized token refresher service
        result = YoutubeTokenRefresherService.refresh!(user)
        
        if result[:success]
          tokens_refreshed += 1
          Rails.logger.info "[YouTube::TokenRefresh] ✅ Successfully refreshed token for user ##{user.id} (subscription ##{subscription.id})"
          
          # Reset failure counter and clear error on successful refresh
          subscription.update_columns(
            token_refresh_failures: 0,
            last_error: nil,
            updated_at: Time.current
          )
          
          # Broadcast success
          DataSyncChannel.broadcast_job_completed(user.id, 'refresh_tokens', 'success')
          
        else
          tokens_failed += 1
          error_type = result[:error]
          is_recoverable = result[:recoverable] != false
          
          Rails.logger.warn "[YouTube::TokenRefresh] ❌ Failed to refresh token for user ##{user.id} (subscription ##{subscription.id}): #{result[:message]}"
          
          # Broadcast failure based on error type
          if !is_recoverable
            DataSyncChannel.broadcast_token_expired(user.id, 'youtube', { message: result[:message] })
            DataSyncChannel.broadcast_job_failed(user.id, 'refresh_tokens', result[:message])
          else
            DataSyncChannel.broadcast_platform_error(user.id, 'youtube', result[:message])
          end
          
          # Handle errors with exponential backoff
          if !is_recoverable
            handle_unrecoverable_token_error(subscription, result)
          else
            handle_recoverable_token_error_with_backoff(subscription, result)
          end
        end
        
      rescue => e
        tokens_failed += 1
        Rails.logger.error "[YouTube::TokenRefresh] ❌ Unexpected error for subscription ##{subscription.id}: #{e.class.name} - #{e.message}"
        Rails.logger.error "[YouTube::TokenRefresh] Backtrace: #{e.backtrace.first(3).join('\n')}"
        
        handle_recoverable_token_error_with_backoff(subscription, { 
          error: 'exception', 
          message: e.message,
          recoverable: true 
        })
      end
    end
    
    duration = Time.current - start_time
    Rails.logger.info "[YouTube::TokenRefresh] ✅ Completed in #{duration.round(2)}s: #{tokens_refreshed} refreshed, #{tokens_failed} failed, #{tokens_skipped} skipped"
    
    # Log warning if high failure rate
    total_processed = tokens_refreshed + tokens_failed
    if total_processed > 0 && tokens_failed.to_f / total_processed > 0.3
      Rails.logger.warn "[YouTube::TokenRefresh] ⚠️ High failure rate: #{tokens_failed}/#{total_processed} failed (#{(tokens_failed.to_f / total_processed * 100).round(1)}%)"
    end
  end

  private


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
    
    # User notification emails not implemented - user must manually check subscription status
  end

  # Handle recoverable errors with exponential backoff
  def handle_recoverable_token_error_with_backoff(subscription, error_result)
    # Increment failure counter
    current_failures = subscription.token_refresh_failures.to_i + 1
    next_retry_delay = BASE_RETRY_DELAY * (2 ** (current_failures - 1))
    
    subscription.update_columns(
      token_refresh_failures: current_failures,
      last_error: "#{error_result[:error]}: #{error_result[:message]}",
      updated_at: Time.current
    )
    
    Rails.logger.info "[YouTube::TokenRefresh] ⚠️ Recoverable error for subscription ##{subscription.id} (attempt #{current_failures}/#{MAX_RETRY_ATTEMPTS}): #{error_result[:message]}"
    Rails.logger.info "[YouTube::TokenRefresh] ⏱️ Next retry in #{next_retry_delay.to_i}s with exponential backoff"
    
    # Disable subscription after max retry attempts
    if current_failures >= MAX_RETRY_ATTEMPTS
      subscription.update_columns(
        active: false,
        last_error: "Token refresh failed #{current_failures} times (recoverable errors)"
      )
      
      Rails.logger.warn "[YouTube::TokenRefresh] 🚫 Disabled subscription ##{subscription.id} after #{current_failures} recoverable failures"
      
      # User notification emails not implemented - user must manually check subscription status
    end
  end

  # Handle recoverable errors - legacy method for compatibility
  def handle_recoverable_token_error(subscription, error_result)
    handle_recoverable_token_error_with_backoff(subscription, error_result)
  end

  # ============== V2 RESILIENT PATH ==============
  def perform_v2
    Rails.logger.info "[YouTube::TokenRefresh::V2] Using YoutubeAccount for token refresh"
    
    # Find all YoutubeAccounts needing refresh (expiring within 10 minutes)
    expiring_accounts = YoutubeAccount.where("expires_at < ?", REFRESH_THRESHOLD.from_now)
    Rails.logger.info "[YouTube::TokenRefresh::V2] Found #{expiring_accounts.count} accounts needing refresh"
    
    refreshed = 0
    failed = 0
    
    expiring_accounts.find_each do |acct|
      begin
        client = Google::YoutubeClient.new(youtube_account: acct)
        client.refresh!
        refreshed += 1
        Rails.logger.info "[YouTube::TokenRefresh::V2] Refreshed token for account #{acct.id}"
      rescue => e
        failed += 1
        Rails.logger.error "[YouTube::TokenRefresh::V2] Failed to refresh account #{acct.id}: #{e.message}"
        acct.update_columns(connection_state: "error") rescue nil
      end
    end
    
    Rails.logger.info "[YouTube::TokenRefresh::V2] Completed: #{refreshed} refreshed, #{failed} failed"
  end
end 