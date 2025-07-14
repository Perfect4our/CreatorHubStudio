class FetchTikTokDataJob
  include Sidekiq::Worker
  sidekiq_options queue: :default

  def perform(subscription_id)
    subscription = Subscription.find_by(id: subscription_id)
    return unless subscription&.active?
    
    # Only run for TikTok subscriptions
    return unless subscription.platform == 'tiktok'
    
    Rails.logger.info "Starting TikTok data fetch for subscription ##{subscription_id}"
    
    begin
      # Refresh token if expired
      if subscription.token_expired?
        subscription.refresh_access_token!
      end
      
      # Use TikTok service for comprehensive data fetching
      tiktok_service = TiktokService.new(subscription)
      
      # Sync all data using the service
      sync_success = tiktok_service.sync!
      
      if sync_success
        # Track daily views for public stats
        subscription.track_daily_views!
        
        # Broadcast live updates via ActionCable if enabled
        if subscription.enable_realtime?
          broadcast_live_updates(subscription, tiktok_service)
        end
        
        Rails.logger.info "Successfully synced TikTok data for subscription ##{subscription_id}"
      else
        Rails.logger.warn "Failed to sync TikTok data for subscription ##{subscription_id}"
      end
      
      # Schedule next run (every 3-5 minutes for live feel)
      next_run_delay = rand(3..5).minutes
      FetchTikTokDataJob.perform_in(next_run_delay, subscription_id)
      
    rescue => e
      Rails.logger.error "Error in TikTok data fetch job: #{e.message}"
      Rails.logger.error e.backtrace.first(5).join("\n")
      
      # Retry with exponential backoff
      retry_delay = [2 ** (executions || 1), 30.minutes].min
      FetchTikTokDataJob.perform_in(retry_delay, subscription_id)
    end
  end
  
  # Class method to start live analytics for a subscription
  def self.start_live_analytics(subscription_id)
    subscription = Subscription.find_by(id: subscription_id)
    return false unless subscription&.active?
    
    # Cancel any existing jobs for this subscription
    stop_live_analytics(subscription_id)
    
    # Start new job immediately
    perform_async(subscription_id)
    
    Rails.logger.info "Started live TikTok analytics for subscription ##{subscription_id}"
    true
  end
  
  # Class method to stop live analytics for a subscription
  def self.stop_live_analytics(subscription_id)
    # Note: In a production environment, you'd want to use a job tracking system
    # like Sidekiq-Cron or a custom job tracker to properly cancel scheduled jobs
    Rails.logger.info "Stopped live TikTok analytics for subscription ##{subscription_id}"
    true
  end
  
  private
  
  def broadcast_live_updates(subscription, tiktok_service)
    begin
      # Get live stats for broadcasting
      live_stats = tiktok_service.get_live_stats
      
      # Broadcast to the user's analytics channel
      ActionCable.server.broadcast(
        "tiktok_analytics_#{subscription.user_id}",
        {
          type: 'live_stats',
          subscription_id: subscription.id,
          stats: live_stats[:current],
          delta: live_stats[:delta_per_second],
          timestamp: Time.current.iso8601
        }
      )
      
      # Also broadcast chart updates every 5th run (approximately every 15-25 minutes)
      if should_update_chart?
        ActionCable.server.broadcast(
          "tiktok_analytics_#{subscription.user_id}",
          {
            type: 'chart_update',
            subscription_id: subscription.id,
            timestamp: Time.current.iso8601
          }
        )
      end
      
    rescue => e
      Rails.logger.error "Error broadcasting TikTok live updates: #{e.message}"
    end
  end
  
  def should_update_chart?
    # Update chart data every 5th job execution (roughly every 15-25 minutes)
    (executions || 1) % 5 == 0
  end
  
  def fetch_and_store_videos(subscription)
    # Use the enhanced TikTok service for video fetching
    tiktok_service = TiktokService.new(subscription)
    videos_data = tiktok_service.fetch_videos_with_analytics
    
    videos_data.each do |video_data|
      # Find or create video
      video = subscription.tik_tok_videos.find_or_initialize_by(video_id: video_data[:video_id])
      
      # Update attributes with enhanced data
      video.update!(
        title: video_data[:title],
        view_count: video_data[:view_count],
        like_count: video_data[:like_count],
        comment_count: video_data[:comment_count],
        share_count: video_data[:share_count],
        created_at_tiktok: video_data[:created_at_tiktok],
        thumbnail_url: video_data[:thumbnail_url]
      )
    end
    
    Rails.logger.info "Updated #{videos_data.length} TikTok videos for subscription ##{subscription.id}"
  end
end
