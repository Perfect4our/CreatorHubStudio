class DataSyncChannel < ApplicationCable::Channel
  def subscribed
    # Subscribe to user-specific data sync updates
    stream_from "data_sync_#{current_user.id}"
    Rails.logger.info "[DataSyncChannel] User #{current_user.id} subscribed to data sync updates"
  end

  def unsubscribed
    Rails.logger.info "[DataSyncChannel] User #{current_user.id} unsubscribed from data sync updates"
  end

  def receive(data)
    Rails.logger.info "[DataSyncChannel] Received data from user #{current_user.id}: #{data}"
    
    case data['action']
    when 'check_views_data'
      # Check if views data is ready and broadcast status
      check_and_broadcast_views_status
    when 'check_videos_data'
      # Check if videos data is ready and broadcast status
      check_and_broadcast_videos_status
    when 'request_status'
      # Send current status of all data types
      broadcast_all_status
    end
  end

  private

  def check_and_broadcast_views_status
    # Check if user has sufficient YouTube daily metrics data
    youtube_subs = current_user.subscriptions.active.where(platform: 'youtube')
    
    if youtube_subs.any?
      # Check for data in the last 28 days
      end_date = Date.yesterday
      start_date = end_date - 27.days
      
      metrics_count = YoutubeDailyMetric.where(
        user_id: current_user.id,
        analytics_date: start_date..end_date
      ).count
      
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
  end

  def check_and_broadcast_videos_status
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
  end

  def broadcast_all_status
    check_and_broadcast_views_status
    check_and_broadcast_videos_status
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
