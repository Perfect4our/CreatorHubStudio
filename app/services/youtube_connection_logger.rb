# YouTube Connection Logging Service
# Provides comprehensive logging for YouTube OAuth and data fetching operations
# Helps debug connection issues and track performance metrics

class YoutubeConnectionLogger
  class << self
    # Log OAuth flow start
    def log_oauth_start(user_id, analytics_enabled: false)
      Rails.logger.info build_log_message(
        event: 'oauth_start',
        user_id: user_id,
        details: {
          analytics_enabled: analytics_enabled,
          timestamp: Time.current.iso8601
        }
      )
    end
    
    # Log OAuth callback processing
    def log_oauth_callback_start(user_id, has_code: false, has_error: false, error_type: nil)
      Rails.logger.info build_log_message(
        event: 'oauth_callback_start',
        user_id: user_id,
        details: {
          has_code: has_code,
          has_error: has_error,
          error_type: error_type,
          timestamp: Time.current.iso8601
        }
      )
    end
    
    # Log token exchange process
    def log_token_exchange(user_id, success: true, duration: nil, error: nil, retry_count: 0)
      level = success ? :info : :error
      Rails.logger.send(level, build_log_message(
        event: 'token_exchange',
        user_id: user_id,
        success: success,
        details: {
          duration_seconds: duration&.round(2),
          retry_count: retry_count,
          error: error,
          timestamp: Time.current.iso8601
        }
      ))
    end
    
    # Log channel discovery process
    def log_channel_discovery(user_id, channels_found: 0, duration: nil, error: nil)
      level = error ? :error : :info
      Rails.logger.send(level, build_log_message(
        event: 'channel_discovery',
        user_id: user_id,
        success: error.nil?,
        details: {
          channels_found: channels_found,
          duration_seconds: duration&.round(2),
          error: error,
          timestamp: Time.current.iso8601
        }
      ))
    end
    
    # Log subscription creation/update
    def log_subscription_processing(user_id, subscription_id, action: 'create', channel_name: nil, error: nil)
      level = error ? :error : :info
      Rails.logger.send(level, build_log_message(
        event: 'subscription_processing',
        user_id: user_id,
        subscription_id: subscription_id,
        success: error.nil?,
        details: {
          action: action,
          channel_name: channel_name,
          error: error,
          timestamp: Time.current.iso8601
        }
      ))
    end
    
    # Log OAuth completion
    def log_oauth_completion(user_id, success: true, channels_connected: 0, duration: nil, error: nil)
      level = success ? :info : :error
      Rails.logger.send(level, build_log_message(
        event: 'oauth_completion',
        user_id: user_id,
        success: success,
        details: {
          channels_connected: channels_connected,
          total_duration_seconds: duration&.round(2),
          error: error,
          timestamp: Time.current.iso8601
        }
      ))
    end
    
    # Log connection health checks
    def log_connection_health_check(subscription_id, status: 'healthy', issues: [])
      level = status == 'healthy' ? :info : :warn
      Rails.logger.send(level, build_log_message(
        event: 'connection_health_check',
        subscription_id: subscription_id,
        details: {
          status: status,
          issues: issues,
          timestamp: Time.current.iso8601
        }
      ))
    end
    
    # Log job enqueueing
    def log_job_enqueue(user_id, job_class, subscription_ids: [], delay: nil)
      Rails.logger.info build_log_message(
        event: 'job_enqueue',
        user_id: user_id,
        details: {
          job_class: job_class,
          subscription_ids: subscription_ids,
          delay_seconds: delay,
          timestamp: Time.current.iso8601
        }
      )
    end
    
    # Log performance metrics
    def log_performance_metric(event_name, duration, user_id: nil, subscription_id: nil, metadata: {})
      Rails.logger.info build_log_message(
        event: 'performance_metric',
        user_id: user_id,
        subscription_id: subscription_id,
        details: {
          metric_name: event_name,
          duration_seconds: duration.round(3),
          metadata: metadata,
          timestamp: Time.current.iso8601
        }
      )
    end
    
    private
    
    def build_log_message(event:, user_id: nil, subscription_id: nil, success: nil, details: {})
      base = {
        service: 'youtube_connection',
        event: event,
        user_id: user_id,
        subscription_id: subscription_id,
        success: success
      }.compact
      
      "[YouTube::Connection] #{base.merge(details).to_json}"
    end
  end
end
