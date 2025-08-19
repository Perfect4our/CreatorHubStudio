require 'net/http'
require 'uri'

class EnhancedDisconnectJob
  include Sidekiq::Worker
  sidekiq_options queue: :default, retry: 2

  # Enhanced disconnection that handles multiple subscriptions and detects duplicates
  # Steps:
  # 1) Revoke provider tokens for all subscriptions
  # 2) Mark all subscriptions inactive and clear credentials  
  # 3) Clear queued Sidekiq jobs tied to these subscriptions
  # 4) Clean up related data (daily metrics, videos, etc.)
  # 5) Detect and report duplicate subscriptions
  def perform(user_id, subscription_ids, hard_delete = false)
    user = User.find_by(id: user_id)
    return unless user

    subscription_ids = Array(subscription_ids) # Ensure it's an array
    
    Rails.logger.info "[EnhancedDisconnect] Starting enhanced disconnect for user #{user_id}"
    Rails.logger.info "[EnhancedDisconnect] Processing #{subscription_ids.count} subscriptions: #{subscription_ids}"

    # Find all subscriptions
    subscriptions = Subscription.where(id: subscription_ids)
    
    if subscriptions.empty?
      Rails.logger.warn "[EnhancedDisconnect] No subscriptions found for IDs: #{subscription_ids}"
      return
    end

    platform = subscriptions.first.platform
    
    # Detect and report duplicates
    detect_and_report_duplicates(user, subscriptions)

    subscriptions.each do |subscription|
      begin
        Rails.logger.info "[EnhancedDisconnect] Processing subscription #{subscription.id}: #{subscription.account_name}"

        # Step 1: Revoke tokens if supported
        revoke_tokens_if_supported(subscription)

        # Step 2: Mark inactive and clear credentials (may already be done by controller)
        # SAFETY CHECK: Don't deactivate subscriptions that were recently updated (within 30 seconds)
        # This prevents race conditions during rapid disconnect/reconnect
        if subscription.updated_at && subscription.updated_at > 30.seconds.ago
          Rails.logger.warn "[EnhancedDisconnect] ⚠️ Skipping subscription #{subscription.id} - recently updated at #{subscription.updated_at} (possible reconnection race condition)"
          return
        end
        
        subscription.update_columns(
          active: false,
          auth_token: nil,
          refresh_token: nil,
          expires_at: nil,
          scope: nil,
          initial_jobs_enqueued: false,
          updated_at: Time.current
        )

        # Step 3: Clear queued jobs for this subscription
        clear_queued_jobs_for_subscription(subscription.id)

        # Step 4: Clean up related data if hard delete
        if hard_delete
          cleanup_subscription_data(subscription)
        end

      rescue => e
        Rails.logger.error "[EnhancedDisconnect] Error processing subscription #{subscription.id}: #{e.message}"
      end
    end

    # Final cleanup: remove any remaining duplicate subscriptions
    cleanup_remaining_duplicates(user, platform)

    # Track disconnection
    begin
      PosthogService.track_platform_disconnection(
        user: user, 
        platform: platform,
        metadata: { 
          subscriptions_cleaned: subscription_ids.count,
          enhanced_cleanup: true 
        }
      )
    rescue => e
      Rails.logger.warn "[EnhancedDisconnect] PostHog tracking failed: #{e.message}"
    end

    Rails.logger.info "[EnhancedDisconnect] Completed enhanced disconnect for #{subscription_ids.count} subscriptions"
  end

  private

  def detect_and_report_duplicates(user, subscriptions)
    platform = subscriptions.first.platform
    
    Rails.logger.info "[EnhancedDisconnect] 🔍 DUPLICATE DETECTION for #{platform}:"
    
    case platform
    when 'youtube'
      # Group by channel_id and google_account_id
      by_channel = subscriptions.group_by(&:channel_id)
      by_google_account = subscriptions.group_by(&:google_account_id)
      
      by_channel.each do |channel_id, subs|
        if subs.count > 1
          Rails.logger.warn "[EnhancedDisconnect] 🚨 Found #{subs.count} subscriptions for channel_id: #{channel_id}"
          Rails.logger.warn "[EnhancedDisconnect] 🚨   Subscription IDs: #{subs.map(&:id)}"
          Rails.logger.warn "[EnhancedDisconnect] 🚨   Created dates: #{subs.map(&:created_at)}"
        end
      end
      
      by_google_account.each do |google_id, subs|
        if subs.count > 1 && google_id.present?
          Rails.logger.warn "[EnhancedDisconnect] 🚨 Found #{subs.count} subscriptions for google_account_id: #{google_id}"
        end
      end
    end
    
    # Check for active subscriptions that should have been caught
    remaining_active = user.subscriptions.active.where(platform: platform)
    if remaining_active.any?
      Rails.logger.warn "[EnhancedDisconnect] 🚨 Found #{remaining_active.count} REMAINING active #{platform} subscriptions!"
      Rails.logger.warn "[EnhancedDisconnect] 🚨   IDs: #{remaining_active.pluck(:id)}"
    end
  end

  def cleanup_remaining_duplicates(user, platform)
    # Final sweep: mark any remaining active subscriptions for this platform as inactive
    remaining = user.subscriptions.active.where(platform: platform)
    
    if remaining.any?
      Rails.logger.info "[EnhancedDisconnect] 🧹 Final cleanup: found #{remaining.count} remaining active #{platform} subscriptions"
      
      remaining.each do |sub|
        Rails.logger.info "[EnhancedDisconnect] 🧹 Cleaning up remaining subscription #{sub.id}: #{sub.account_name}"
        sub.update_columns(
          active: false,
          auth_token: nil,
          refresh_token: nil,
          expires_at: nil,
          updated_at: Time.current
        )
      end
    end
  end

  def cleanup_subscription_data(subscription)
    Rails.logger.info "[EnhancedDisconnect] 🗑️ Hard deleting data for subscription #{subscription.id}"
    
    case subscription.platform
    when 'youtube'
      # Clean up YouTube-specific data
      YoutubeDailyMetric.where(subscription_id: subscription.id).delete_all
      YoutubeVideo.where(subscription_id: subscription.id).delete_all
      DailyViewTracking.where(subscription_id: subscription.id).delete_all
    when 'tiktok'
      # Clean up TikTok-specific data
      TikTokVideo.where(subscription_id: subscription.id).delete_all if defined?(TikTokVideo)
      DailyViewTracking.where(subscription_id: subscription.id).delete_all
    end
    
    # Delete the subscription record itself
    subscription.destroy!
    Rails.logger.info "[EnhancedDisconnect] 🗑️ Subscription #{subscription.id} completely removed"
  end

  def revoke_tokens_if_supported(subscription)
    case subscription.platform
    when 'youtube'
      # Attempt to revoke Google tokens via OAuth2 revoke endpoint
      tokens = [subscription.refresh_token, subscription.auth_token].compact.uniq
      tokens.each do |token|
        begin
          uri = URI.parse('https://oauth2.googleapis.com/revoke')
          http = Net::HTTP.new(uri.host, uri.port)
          http.use_ssl = true
          req = Net::HTTP::Post.new(uri.request_uri)
          req.set_form_data({ token: token })
          res = http.request(req)
          Rails.logger.info "[EnhancedDisconnect] YouTube token revoke status (#{token == subscription.refresh_token ? 'refresh' : 'access'}): #{res.code}"
        rescue => e
          Rails.logger.warn "[EnhancedDisconnect] Failed to revoke YouTube token: #{e.message}"
        end
      end
    when 'tiktok'
      # TODO: Implement TikTok revoke if needed
    else
      # No-op for other platforms
    end
  end

  def clear_queued_jobs_for_subscription(subscription_id)
    require 'sidekiq/api'

    job_classes = %w[
      FetchYoutubeAnalyticsJob 
      FetchYoutubeVideosJob 
      YoutubeViewSnapshotJob 
      GenerateDailyViewTrackingJob
      RefreshYoutubeTokensJob
    ]

    targets = [Sidekiq::Queue.new('default'), Sidekiq::RetrySet.new, Sidekiq::ScheduledSet.new]
    total_cleared = 0
    
    targets.each do |set|
      set.each do |job|
        begin
          klass = job.respond_to?(:klass) ? job.klass : job.item['class']
          args = job.respond_to?(:args) ? job.args : job.item['args']
          
          # Check if this job is related to our subscription
          if args.is_a?(Array) && (args.first == subscription_id || args.include?(subscription_id))
            if job_classes.include?(klass)
              Rails.logger.info "[EnhancedDisconnect] Removing queued job #{klass} for subscription #{subscription_id}"
              job.delete
              total_cleared += 1
            end
          end
        rescue => e
          Rails.logger.warn "[EnhancedDisconnect] Failed to inspect/delete job: #{e.message}"
        end
      end
    end
    
    Rails.logger.info "[EnhancedDisconnect] Cleared #{total_cleared} queued jobs for subscription #{subscription_id}"
  end
end
