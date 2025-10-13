# DataSyncChannel - Simplified for Essential Real-time Features Only
# Only handles truly real-time notifications that can't be replaced by HTTP polling
# All data loading and status checking has been moved to HTTP polling endpoints
class DataSyncChannel < ApplicationCable::Channel
  def subscribed
    # Support bootstrap UUID streaming (no auth required for short-lived UUIDs)
    if params[:bootstrap_uuid].present?
      uuid = params[:bootstrap_uuid]
      stream_from "bootstrap:#{uuid}"
      Rails.logger.info "[DataSyncChannel] Subscribed to bootstrap:#{uuid}"
      return
    end

    # Regular user streaming (requires authentication)
    return reject unless current_user

    # Deny if a user_id param is provided and does not match the signed connection user
    requested_user_id = params[:user_id].presence
    if requested_user_id && requested_user_id.to_i != current_user.id
      Rails.logger.warn "[DataSyncChannel] Subscription rejected due to user mismatch (param #{requested_user_id} != current_user #{current_user.id})"
      return reject
    end

    # Subscribe to user-specific real-time notifications
    stream_from "data_sync_#{current_user.id}"
    Rails.logger.info "[DataSyncChannel] User #{current_user.id} subscribed to critical notifications"
  rescue => e
    Rails.logger.error "[DataSyncChannel] Subscription error: #{e.message}"
    reject
  end

  def unsubscribed
    Rails.logger.info "[DataSyncChannel] User #{current_user.id} unsubscribed from critical notifications"
  end

  # =====================================================================
  # ESSENTIAL REAL-TIME FEATURES ONLY
  # =====================================================================
  
  # ===== PHASE 4+: Dashboard Real-time Updates =====
  # Expected message schemas for dashboard updates (used by jobs when OAUTH_V2_PIPELINE is true):
  #
  # 1. KPI Update (from FetchYoutubeAnalyticsJob):
  #    { type: "kpi_update", account_id: 123, data: { 
  #        subscribers: 1234, views: 56789, watch_time: 890, revenue: 12.34,
  #        hourly_velocity: 2.5, daily_subscriber_gain: 10, daily_subscriber_loss: 2,
  #        last_updated_at: "2025-10-03T12:00:00Z" 
  #    }}
  #
  # 2. Chart Update (from FetchYoutubeAnalyticsJob or FetchYoutubeVideosJob):
  #    { type: "chart_update", account_id: 123, data: { 
  #        series: [{ date: "2025-10-01", views: 1234, watch_time: 456 }, ...] 
  #    }}
  #
  # These messages are broadcast to "data_sync_#{user_id}" and consumed by Stimulus controllers
  # on the dashboard for live updates without page refresh.

  # Broadcast KPI updates (used by Phase 2+ jobs)
  def self.broadcast_kpi_update(user_id, account_id, kpi_data)
    return unless user_id && kpi_data.is_a?(Hash)
    
    Rails.logger.info "[DataSyncChannel] Broadcasting KPI update - user: #{user_id}, account: #{account_id}"
    
    ActionCable.server.broadcast("data_sync_#{user_id}", {
      type: 'kpi_update',
      account_id: account_id,
      data: kpi_data.merge(last_updated_at: Time.current.iso8601),
      timestamp: Time.current.iso8601
    })
  end

  # Broadcast chart data updates (used by Phase 2+ jobs)
  def self.broadcast_chart_update(user_id, account_id, chart_data)
    return unless user_id && chart_data.is_a?(Hash)
    
    Rails.logger.info "[DataSyncChannel] Broadcasting chart update - user: #{user_id}, account: #{account_id}"
    
    ActionCable.server.broadcast("data_sync_#{user_id}", {
      type: 'chart_update',
      account_id: account_id,
      data: chart_data,
      timestamp: Time.current.iso8601
    })
  end

  # =====================================================================

  # Class method to broadcast live subscriber count updates
  # Used for real-time subscriber milestone notifications
  def self.broadcast_live_subscriber_update(user_id, count, change = nil)
    return unless user_id && count
    
    Rails.logger.info "[DataSyncChannel] Broadcasting live subscriber update - user: #{user_id}, count: #{count}"
    
    ActionCable.server.broadcast("data_sync_#{user_id}", {
      type: 'live_subscriber_update',
      count: count,
      change: change,
      timestamp: Time.current.iso8601
    })
  end

  # Class method to broadcast token expiration warnings
  # Critical for user authentication state
  def self.broadcast_token_expiration_warning(user_id, platform, expires_at)
    return unless user_id && platform && expires_at
    
    Rails.logger.info "[DataSyncChannel] Broadcasting token expiration warning - user: #{user_id}, platform: #{platform}"
    
    ActionCable.server.broadcast("data_sync_#{user_id}", {
      type: 'token_expiration_warning',
      platform: platform,
      expires_at: expires_at,
      urgency: 'high',
      timestamp: Time.current.iso8601
    })
  end

  # Class method to broadcast critical system errors
  # For errors that require immediate user attention
  def self.broadcast_critical_error(user_id, error_type, message, platform = nil)
    return unless user_id && error_type && message
    
    Rails.logger.error "[DataSyncChannel] Broadcasting critical error - user: #{user_id}, type: #{error_type}"
    
    ActionCable.server.broadcast("data_sync_#{user_id}", {
      type: 'critical_error',
      error_type: error_type,
      message: message,
      platform: platform,
      urgency: 'critical',
      timestamp: Time.current.iso8601
    })
  end

  # Class method to broadcast platform connection status changes
  # For immediate connection/disconnection notifications
  def self.broadcast_platform_status(user_id, platform, status, data = {})
    return unless user_id && platform && status
    
    Rails.logger.info "[DataSyncChannel] Broadcasting platform status - user: #{user_id}, platform: #{platform}, status: #{status}"
    
    ActionCable.server.broadcast("data_sync_#{user_id}", {
      type: 'platform_status_change',
      platform: platform,
      status: status, # 'connected', 'disconnected', 'error'
      data: data,
      timestamp: Time.current.iso8601
    })
  end

  # Class method to broadcast quota/rate limit warnings
  # Critical for API usage monitoring
  def self.broadcast_quota_warning(user_id, platform, quota_type, usage_percent)
    return unless user_id && platform && quota_type
    
    Rails.logger.warn "[DataSyncChannel] Broadcasting quota warning - user: #{user_id}, platform: #{platform}, usage: #{usage_percent}%"
    
    urgency = case usage_percent
             when 90..Float::INFINITY then 'critical'
             when 80..89 then 'high'
             else 'medium'
             end
    
    ActionCable.server.broadcast("data_sync_#{user_id}", {
      type: 'quota_warning',
      platform: platform,
      quota_type: quota_type,
      usage_percent: usage_percent,
      urgency: urgency,
      timestamp: Time.current.iso8601
    })
  end

  # Class method to broadcast real-time milestone achievements
  # For celebrating user achievements as they happen
  def self.broadcast_milestone_achieved(user_id, milestone_type, value, platform = nil)
    return unless user_id && milestone_type && value
    
    Rails.logger.info "[DataSyncChannel] Broadcasting milestone - user: #{user_id}, type: #{milestone_type}, value: #{value}"
    
    ActionCable.server.broadcast("data_sync_#{user_id}", {
      type: 'milestone_achieved',
      milestone_type: milestone_type, # 'subscribers', 'views', 'videos'
      value: value,
      platform: platform,
      celebration: true,
      timestamp: Time.current.iso8601
    })
  end

  # Class method to broadcast security alerts
  # For unauthorized access attempts or security issues
  def self.broadcast_security_alert(user_id, alert_type, message, severity = 'high')
    return unless user_id && alert_type && message
    
    Rails.logger.warn "[DataSyncChannel] Broadcasting security alert - user: #{user_id}, type: #{alert_type}"
    
    ActionCable.server.broadcast("data_sync_#{user_id}", {
      type: 'security_alert',
      alert_type: alert_type,
      message: message,
      severity: severity,
      timestamp: Time.current.iso8601
    })
  end

  # =====================================================================
  # DEPRECATED METHODS - KEPT FOR BACKWARD COMPATIBILITY
  # These will be removed in future versions as they're replaced by HTTP polling
  # =====================================================================

  def self.broadcast_job_completion(user_id, job_type, status, data = {})
    # DEPRECATED: Job status is now handled by HTTP polling
    # This method is kept for backward compatibility but does nothing
    Rails.logger.debug "[DataSyncChannel] DEPRECATED: broadcast_job_completion called for user #{user_id}"
  end

  def self.broadcast_job_completed(user_id, job_type, status, data = {})
    # DEPRECATED: Job status is now handled by HTTP polling
    Rails.logger.debug "[DataSyncChannel] DEPRECATED: broadcast_job_completed called for user #{user_id}"
  end

  def self.broadcast_job_started(user_id, job_type, data = {})
    # DEPRECATED: Job status is now handled by HTTP polling
    Rails.logger.debug "[DataSyncChannel] DEPRECATED: broadcast_job_started called for user #{user_id}"
  end

  def self.broadcast_job_failed(user_id, job_type, error, data = {})
    # DEPRECATED: Job failures are now handled by HTTP polling and error endpoints
    Rails.logger.debug "[DataSyncChannel] DEPRECATED: broadcast_job_failed called for user #{user_id}"
  end

  def self.broadcast_analytics_job_completed(user_id, status, data = {})
    # DEPRECATED: Analytics status is now handled by HTTP polling
    Rails.logger.debug "[DataSyncChannel] DEPRECATED: broadcast_analytics_job_completed called for user #{user_id}"
  end

  def self.broadcast_kpi_updated(user_id, kpi_data)
    # DEPRECATED: KPI updates are now handled by HTTP polling
    Rails.logger.debug "[DataSyncChannel] DEPRECATED: broadcast_kpi_updated called for user #{user_id}"
  end

  def self.broadcast_videos_updated(user_id, videos_count)
    # DEPRECATED: Video updates are now handled by HTTP polling
    Rails.logger.debug "[DataSyncChannel] DEPRECATED: broadcast_videos_updated called for user #{user_id}"
  end

  def self.broadcast_dashboard_ready(user_id)
    # DEPRECATED: Dashboard readiness is now handled by HTTP polling
    Rails.logger.debug "[DataSyncChannel] DEPRECATED: broadcast_dashboard_ready called for user #{user_id}"
  end

  def self.broadcast_data_ready(user_id, data_type, ready, extra_data = {})
    # DEPRECATED: Data readiness is now handled by HTTP polling
    Rails.logger.debug "[DataSyncChannel] DEPRECATED: broadcast_data_ready called for user #{user_id}"
  end

  def self.broadcast_video_fetch_completed(user_id, status, data = {})
    # DEPRECATED: Video fetch status is now handled by HTTP polling
    Rails.logger.debug "[DataSyncChannel] DEPRECATED: broadcast_video_fetch_completed called for user #{user_id}"
  end

  # Legacy alias methods for backward compatibility
  def self.broadcast_platform_connected(user_id, platform, data = {})
    broadcast_platform_status(user_id, platform, 'connected', data)
  end

  def self.broadcast_platform_disconnected(user_id, platform, data = {})
    broadcast_platform_status(user_id, platform, 'disconnected', data)
  end

  def self.broadcast_platform_error(user_id, platform, error, data = {})
    broadcast_critical_error(user_id, 'platform_error', error, platform)
  end

  def self.broadcast_token_expired(user_id, platform, data = {})
    # Convert to token expiration warning
    expires_at = data[:expires_at] || Time.current
    broadcast_token_expiration_warning(user_id, platform, expires_at)
  end

  def self.broadcast_subscriber_update(user_id, subscriber_data = {})
    # DEPRECATED: Subscriber updates are now handled by HTTP polling
    # This method is kept for backward compatibility but does nothing
    Rails.logger.debug "[DataSyncChannel] DEPRECATED: broadcast_subscriber_update called for user #{user_id}"
  end
end