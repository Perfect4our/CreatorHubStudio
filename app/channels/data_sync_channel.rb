class DataSyncChannel < ApplicationCable::Channel
  def subscribed
    return reject unless current_user
    
    # Subscribe to user-specific data sync updates
    stream_from "data_sync_#{current_user.id}"
    Rails.logger.info "[DataSyncChannel] User #{current_user.id} subscribed to data sync updates"
  rescue => e
    Rails.logger.error "[DataSyncChannel] Subscription error: #{e.message}"
    reject
  end

  def unsubscribed
    Rails.logger.info "[DataSyncChannel] User #{current_user.id} unsubscribed from data sync updates"
  end

  def receive(data)
    Rails.logger.info "[DataSyncChannel] Received data: #{data.inspect} for user #{current_user&.id}"
    
    unless current_user
      Rails.logger.error "[DataSyncChannel] No current_user - rejecting request"
      return
    end
    
    case data['action']
    when 'check_views_data'
      check_and_broadcast_views_status
    when 'check_videos_data'
      check_and_broadcast_videos_status
    when 'check_kpi_data'
      check_and_broadcast_kpi_status
    when 'check_subscriber_data'
      check_and_broadcast_subscriber_status
    when 'request_status'
      broadcast_all_status
    else
      Rails.logger.warn "[DataSyncChannel] Unknown action: #{data['action']}"
    end
  rescue => e
    Rails.logger.error "[DataSyncChannel] Error processing action '#{data['action']}': #{e.message}"
  end

  # Direct method handlers (ActionCable calls these directly)
  def request_status
    Rails.logger.info "[DataSyncChannel] Requesting status for user #{current_user&.id}"
    broadcast_all_status
  rescue => e
    Rails.logger.error "[DataSyncChannel] Error in request_status: #{e.message}"
  end

  def check_views_data
    Rails.logger.info "[DataSyncChannel] Checking views data for user #{current_user&.id}"
    check_and_broadcast_views_status
  rescue => e
    Rails.logger.error "[DataSyncChannel] Error in check_views_data: #{e.message}"
  end

  def check_videos_data
    Rails.logger.info "[DataSyncChannel] Checking videos data for user #{current_user&.id}"
    check_and_broadcast_videos_status
  rescue => e
    Rails.logger.error "[DataSyncChannel] Error in check_videos_data: #{e.message}"
  end

  def check_kpi_data
    Rails.logger.info "[DataSyncChannel] Checking KPI data for user #{current_user&.id}"
    check_and_broadcast_kpi_status
  rescue => e
    Rails.logger.error "[DataSyncChannel] Error in check_kpi_data: #{e.message}"
  end

  def check_subscriber_data
    Rails.logger.info "[DataSyncChannel] Checking subscriber data for user #{current_user&.id}"
    check_and_broadcast_subscriber_status
  rescue => e
    Rails.logger.error "[DataSyncChannel] Error in check_subscriber_data: #{e.message}"
  end

  private

  def check_and_broadcast_views_status
    return unless current_user
    
    begin
      # Check if user has sufficient YouTube daily metrics data
      youtube_subs = current_user.subscriptions.active.where(platform: 'youtube')
      
      if youtube_subs.any?
        # Check for data in the last 28 days
        end_date = Date.yesterday
        start_date = end_date - 27.days
        
        # Check for metrics by subscription_id (new approach) OR user_id (legacy)
        metrics_count = YoutubeDailyMetric.where(
          subscription_id: youtube_subs.pluck(:id)
        ).where(analytics_date: start_date..end_date).count
        
        # Fallback to user_id approach for legacy data
        if metrics_count == 0
          metrics_count = YoutubeDailyMetric.where(
            user_id: current_user.id,
            analytics_date: start_date..end_date
          ).count
        end
        
        # Consider data "ready" if we have at least 7 days of data (including estimates)
        views_ready = metrics_count >= 7
        
        Rails.logger.info "[DataSyncChannel] Views data check - metrics_count: #{metrics_count}, ready: #{views_ready}"
        
        ActionCable.server.broadcast("data_sync_#{current_user.id}", {
          type: 'views_data_status',
          ready: views_ready,
          metrics_count: metrics_count,
          timestamp: Time.current.iso8601
        })
      else
        ActionCable.server.broadcast("data_sync_#{current_user.id}", {
          type: 'views_data_status',
          ready: false,
          error: 'No active YouTube subscriptions',
          timestamp: Time.current.iso8601
        })
      end
    rescue => e
      Rails.logger.error "[DataSyncChannel] Error in check_and_broadcast_views_status: #{e.message}"
      ActionCable.server.broadcast("data_sync_#{current_user.id}", {
        type: 'views_data_status',
        ready: false,
        error: e.message,
        timestamp: Time.current.iso8601
      })
    end
  end

  def check_and_broadcast_videos_status
    return unless current_user
    
    begin
      # Check if user has videos data
      youtube_subs = current_user.subscriptions.active.where(platform: 'youtube')
      
      if youtube_subs.any?
        total_videos = YoutubeVideo.joins(:subscription)
                                  .where(subscriptions: { user_id: current_user.id, active: true })
                                  .count
        
        # Consider videos "ready" when we have at least 50 videos (we'll aim for 100 but 50+ is good start)
        videos_ready = total_videos >= 50
        
        Rails.logger.info "[DataSyncChannel] Videos data check - total_videos: #{total_videos}, ready: #{videos_ready}"
        
        ActionCable.server.broadcast("data_sync_#{current_user.id}", {
          type: 'videos_data_status',
          ready: videos_ready,
          videos_count: total_videos,
          timestamp: Time.current.iso8601
        })
      else
        ActionCable.server.broadcast("data_sync_#{current_user.id}", {
          type: 'videos_data_status',
          ready: false,
          error: 'No active YouTube subscriptions',
          timestamp: Time.current.iso8601
        })
      end
    rescue => e
      Rails.logger.error "[DataSyncChannel] Error in check_and_broadcast_videos_status: #{e.message}"
      ActionCable.server.broadcast("data_sync_#{current_user.id}", {
        type: 'videos_data_status',
        ready: false,
        error: e.message,
        timestamp: Time.current.iso8601
      })
    end
  end

  def check_and_broadcast_kpi_status
    return unless current_user
    
    begin
      # Check if user has KPI data available
      youtube_subs = current_user.subscriptions.active.where(platform: 'youtube')
      
      if youtube_subs.any?
        # Check for recent metrics data
        end_date = Date.yesterday
        start_date = end_date - 6.days # Last 7 days
        
        metrics_count = YoutubeDailyMetric.where(
          subscription_id: youtube_subs.pluck(:id)
        ).where(analytics_date: start_date..end_date).count
        
        # KPI is ready if we have some recent data
        kpi_ready = metrics_count > 0
        
        Rails.logger.info "[DataSyncChannel] KPI data check - metrics_count: #{metrics_count}, ready: #{kpi_ready}"
        
        ActionCable.server.broadcast("data_sync_#{current_user.id}", {
          type: 'kpi_data_updated',
          ready: kpi_ready,
          metrics_count: metrics_count,
          timestamp: Time.current.iso8601
        })
      else
        ActionCable.server.broadcast("data_sync_#{current_user.id}", {
          type: 'kpi_data_updated',
          ready: false,
          error: 'No active YouTube subscriptions',
          timestamp: Time.current.iso8601
        })
      end
    rescue => e
      Rails.logger.error "[DataSyncChannel] Error in check_and_broadcast_kpi_status: #{e.message}"
      ActionCable.server.broadcast("data_sync_#{current_user.id}", {
        type: 'kpi_data_updated',
        ready: false,
        error: e.message,
        timestamp: Time.current.iso8601
      })
    end
  end

  def check_and_broadcast_subscriber_status
    return unless current_user
    
    begin
      # Check if user has subscriber data
      youtube_subs = current_user.subscriptions.active.where(platform: 'youtube')
      
      if youtube_subs.any?
        # Get latest subscriber data
        latest_subscriber_data = YoutubeDailyMetric.where(
          subscription_id: youtube_subs.pluck(:id)
        ).where('analytics_date >= ?', 7.days.ago)
         .order(analytics_date: :desc)
         .first
        
        subscriber_ready = latest_subscriber_data.present?
        
        subscriber_info = if subscriber_ready
          {
            total_subscribers: latest_subscriber_data.subscribers || 0,
            daily_gain: calculate_daily_subscriber_change(latest_subscriber_data) || 0,
            daily_loss: 0, # Loss data not available in current schema
            hourly_velocity: calculate_hourly_velocity(youtube_subs),
            last_update: latest_subscriber_data.analytics_date
          }
        else
          {}
        end
        
        Rails.logger.info "[DataSyncChannel] Subscriber data check - ready: #{subscriber_ready}"
        
        ActionCable.server.broadcast("data_sync_#{current_user.id}", {
          type: 'live_subscriber_update',
          ready: subscriber_ready,
          subscriber_data: subscriber_info,
          timestamp: Time.current.iso8601
        })
      else
        ActionCable.server.broadcast("data_sync_#{current_user.id}", {
          type: 'live_subscriber_update',
          ready: false,
          error: 'No active YouTube subscriptions',
          timestamp: Time.current.iso8601
        })
      end
    rescue => e
      Rails.logger.error "[DataSyncChannel] Error in check_and_broadcast_subscriber_status: #{e.message}"
      ActionCable.server.broadcast("data_sync_#{current_user.id}", {
        type: 'live_subscriber_update',
        ready: false,
        error: e.message,
        timestamp: Time.current.iso8601
      })
    end
  end

  def calculate_daily_subscriber_change(latest_metric)
    return 0 unless latest_metric&.subscription_id
    
    # Get the previous day's metric for comparison
    previous_metric = YoutubeDailyMetric.where(
      subscription_id: latest_metric.subscription_id
    ).where('analytics_date < ?', latest_metric.analytics_date)
     .order(analytics_date: :desc)
     .first
    
    return 0 unless previous_metric
    
    # Calculate the difference
    (latest_metric.subscribers || 0) - (previous_metric.subscribers || 0)
  end

  def calculate_hourly_velocity(subscriptions)
    # Simple velocity calculation based on recent data
    recent_metrics = YoutubeDailyMetric.where(
      subscription_id: subscriptions.pluck(:id)
    ).where('analytics_date >= ?', 3.days.ago)
     .order(analytics_date: :desc)
     .limit(3)
    
    return 0.0 if recent_metrics.count < 2
    
    # Calculate average daily change
    total_change = recent_metrics.last.subscribers - recent_metrics.first.subscribers
    avg_daily_change = total_change.to_f / recent_metrics.count
    
    # Convert to hourly (rough estimate)
    avg_daily_change / 24.0
  end

  def broadcast_all_status
    begin
      Rails.logger.debug "[DataSyncChannel] Broadcasting all status for user #{current_user.id}"
      check_and_broadcast_views_status
      check_and_broadcast_videos_status
      check_and_broadcast_kpi_status
      check_and_broadcast_subscriber_status
      Rails.logger.debug "[DataSyncChannel] ✅ Successfully broadcasted all status"
    rescue => e
      Rails.logger.error "[DataSyncChannel] Error in broadcast_all_status: #{e.message}"
      Rails.logger.error e.backtrace.first(5).join("\n")
    end
  end

  # Class method to broadcast job completion
  def self.broadcast_job_completion(user_id, job_type, status, data = {})
    Rails.logger.info "[DataSyncChannel] Broadcasting job completion - user: #{user_id}, job: #{job_type}, status: #{status}"
    
    ActionCable.server.broadcast("data_sync_#{user_id}", {
      type: 'job_completion',
      job_type: job_type,
      status: status,
      data: data,
      timestamp: Time.current.iso8601
    })
  end

  # Alias for consistent naming
  def self.broadcast_job_completed(user_id, job_type, status, data = {})
    broadcast_job_completion(user_id, job_type, status, data)
  end

  # Class method to broadcast job started
  def self.broadcast_job_started(user_id, job_type, data = {})
    Rails.logger.info "[DataSyncChannel] Broadcasting job started - user: #{user_id}, job: #{job_type}"
    
    ActionCable.server.broadcast("data_sync_#{user_id}", {
      type: 'job_started',
      job_type: job_type,
      data: data,
      timestamp: Time.current.iso8601
    })
  end

  # Class method to broadcast job failed
  def self.broadcast_job_failed(user_id, job_type, error, data = {})
    Rails.logger.info "[DataSyncChannel] Broadcasting job failed - user: #{user_id}, job: #{job_type}, error: #{error}"
    
    ActionCable.server.broadcast("data_sync_#{user_id}", {
      type: 'job_failed',
      job_type: job_type,
      error: error,
      data: data,
      timestamp: Time.current.iso8601
    })
  end

  # Class method to broadcast platform connection status
  def self.broadcast_platform_connected(user_id, platform, data = {})
    Rails.logger.info "[DataSyncChannel] Broadcasting platform connected - user: #{user_id}, platform: #{platform}"
    
    ActionCable.server.broadcast("data_sync_#{user_id}", {
      type: 'platform_connected',
      platform: platform,
      data: data,
      timestamp: Time.current.iso8601
    })
  end

  def self.broadcast_platform_disconnected(user_id, platform, data = {})
    Rails.logger.info "[DataSyncChannel] Broadcasting platform disconnected - user: #{user_id}, platform: #{platform}"
    
    ActionCable.server.broadcast("data_sync_#{user_id}", {
      type: 'platform_disconnected',
      platform: platform,
      data: data,
      timestamp: Time.current.iso8601
    })
  end

  def self.broadcast_platform_error(user_id, platform, error, data = {})
    Rails.logger.info "[DataSyncChannel] Broadcasting platform error - user: #{user_id}, platform: #{platform}, error: #{error}"
    
    ActionCable.server.broadcast("data_sync_#{user_id}", {
      type: 'platform_error',
      platform: platform,
      error: error,
      data: data,
      timestamp: Time.current.iso8601
    })
  end

  # Class method to broadcast analytics job completion specifically
  def self.broadcast_analytics_job_completed(user_id, status, data = {})
    Rails.logger.info "[DataSyncChannel] Broadcasting analytics job completion - user: #{user_id}, status: #{status}"
    
    ActionCable.server.broadcast("data_sync_#{user_id}", {
      type: 'analytics_job_completed',
      status: status,
      data: data,
      timestamp: Time.current.iso8601
    })
  end

  # Class method to broadcast video fetch completion
  def self.broadcast_video_fetch_completed(user_id, status, data = {})
    Rails.logger.info "[DataSyncChannel] Broadcasting video fetch completion - user: #{user_id}, status: #{status}"
    
    ActionCable.server.broadcast("data_sync_#{user_id}", {
      type: 'video_fetch_completed',
      status: status,
      data: data,
      timestamp: Time.current.iso8601
    })
  end

  # Class method to broadcast KPI data update
  def self.broadcast_kpi_updated(user_id, kpi_data)
    Rails.logger.info "[DataSyncChannel] Broadcasting KPI update - user: #{user_id}"
    
    ActionCable.server.broadcast("data_sync_#{user_id}", {
      type: 'kpi_data_updated',
      kpi_data: kpi_data,
      timestamp: Time.current.iso8601
    })
  end

  # Class method to broadcast subscriber update
  def self.broadcast_subscriber_update(user_id, subscriber_data)
    Rails.logger.info "[DataSyncChannel] Broadcasting subscriber update - user: #{user_id}"
    
    ActionCable.server.broadcast("data_sync_#{user_id}", {
      type: 'live_subscriber_update',
      subscriber_data: subscriber_data,
      timestamp: Time.current.iso8601
    })
  end

  # Class method to broadcast token expired
  def self.broadcast_token_expired(user_id, platform, data = {})
    Rails.logger.info "[DataSyncChannel] Broadcasting token expired - user: #{user_id}, platform: #{platform}"
    
    ActionCable.server.broadcast("data_sync_#{user_id}", {
      type: 'token_expired',
      platform: platform,
      data: data,
      timestamp: Time.current.iso8601
    })
  end

  # Class method to broadcast dashboard-wide loading state
  def self.broadcast_dashboard_loading(user_id, loading_states = {})
    Rails.logger.info "[DataSyncChannel] Broadcasting dashboard loading - user: #{user_id}"
    
    ActionCable.server.broadcast("data_sync_#{user_id}", {
      type: 'dashboard_loading',
      loading_states: loading_states,
      timestamp: Time.current.iso8601
    })
  end

  # Class method to broadcast when all initial jobs are complete
  def self.broadcast_dashboard_ready(user_id)
    Rails.logger.info "[DataSyncChannel] Broadcasting dashboard ready - user: #{user_id}"
    
    ActionCable.server.broadcast("data_sync_#{user_id}", {
      type: 'dashboard_ready',
      timestamp: Time.current.iso8601
    })
  end

  # Class method to broadcast video updates
  def self.broadcast_videos_updated(user_id, videos_count)
    Rails.logger.info "[DataSyncChannel] Broadcasting videos update - user: #{user_id}, count: #{videos_count}"
    
    ActionCable.server.broadcast("data_sync_#{user_id}", {
      type: 'videos_data_status',
      ready: videos_count > 0,
      videos_count: videos_count,
      timestamp: Time.current.iso8601
    })
  end

  # Class method to broadcast platform insights update
  def self.broadcast_platform_insights_updated(user_id, platform, insights_data = {})
    Rails.logger.info "[DataSyncChannel] Broadcasting platform insights update - user: #{user_id}, platform: #{platform}"
    
    ActionCable.server.broadcast("data_sync_#{user_id}", {
      type: 'platform_insights_updated',
      platform: platform,
      insights_data: insights_data,
      timestamp: Time.current.iso8601
    })
  end

  # Class method to broadcast data ready status
  def self.broadcast_data_ready(user_id, data_type, ready, extra_data = {})
    Rails.logger.info "[DataSyncChannel] Broadcasting data ready status - user: #{user_id}, type: #{data_type}, ready: #{ready}"
    
    ActionCable.server.broadcast("data_sync_#{user_id}", {
      type: "#{data_type}_data_status",
      ready: ready,
      timestamp: Time.current.iso8601,
      **extra_data
    })
  end
end
