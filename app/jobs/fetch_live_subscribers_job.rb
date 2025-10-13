class FetchLiveSubscribersJob
  include Sidekiq::Worker
  sidekiq_options queue: :default

  def perform(user_id = nil)
    if user_id.present?
      Rails.logger.info "[LiveSubscribers] 🔴 Starting live subscriber fetch job for user #{user_id}"
    else
      Rails.logger.info "[LiveSubscribers] 🔴 Starting live subscriber fetch job for all users"
    end
    
    start_time = Time.current
    processed_count = 0
    error_count = 0
    user_ids_to_notify = []
    
    begin
      # Find active YouTube subscriptions (filtered by user if specified)
      youtube_subscriptions = Subscription.joins(:user)
                                         .where(platform: 'youtube', active: true)
                                         .where.not(channel_id: [nil, ''])
      
      # Filter by specific user if provided
      if user_id.present?
        youtube_subscriptions = youtube_subscriptions.where(user_id: user_id)
      end
      
      Rails.logger.info "[LiveSubscribers] 📊 Found #{youtube_subscriptions.count} YouTube subscriptions to process"
      
      # Broadcast job started to all users (active method for real-time updates)
      youtube_subscriptions.distinct.pluck(:user_id).each do |found_user_id|
        user_ids_to_notify << found_user_id
        
        # Broadcast that subscriber fetch is starting (triggers loading animation)
        ActionCable.server.broadcast("data_sync_#{found_user_id}", {
          type: 'subscriber_job_started',
          timestamp: Time.current.iso8601
        })
        Rails.logger.info "[LiveSubscribers] 📡 Broadcasted job start to user #{found_user_id}"
      end
      
      youtube_subscriptions.find_each do |subscription|
        begin
          # Skip if subscription doesn't have valid tokens
          unless subscription.auth_token.present?
            Rails.logger.warn "[LiveSubscribers] ⚠️ Skipping subscription #{subscription.id} - no valid auth token"
            next
          end
          
          # Fetch live subscriber metrics using consolidated YoutubeService
          YoutubeService.fetch_live_subscriber_metrics(subscription)
          processed_count += 1
          
          # Small delay to avoid hitting rate limits
          sleep(0.5) if youtube_subscriptions.count > 10
          
        rescue => e
          error_count += 1
          Rails.logger.error "[LiveSubscribers] ❌ Error processing subscription #{subscription.id}: #{e.message}"
        end
      end
      
    rescue => e
      Rails.logger.error "[LiveSubscribers] ❌ Fatal error in job: #{e.message}"
      Rails.logger.error "[LiveSubscribers] 🔍 Backtrace: #{e.backtrace.first(5).join('\n')}"
      
      # Broadcast failure to all users
      user_ids_to_notify.uniq.each do |user_id|
        DataSyncChannel.broadcast_job_failed(user_id, 'fetch_live_subscribers', e.message)
      end
      
      raise e
    end
    
    duration = Time.current - start_time
    
    Rails.logger.info "[LiveSubscribers] ✅ Job completed in #{duration.round(2)}s"
    Rails.logger.info "[LiveSubscribers] 📊 Processed: #{processed_count}, Errors: #{error_count}"
    
    # Broadcast completion to all users
    user_ids_to_notify.uniq.each do |user_id|
      DataSyncChannel.broadcast_job_completed(user_id, 'fetch_live_subscribers', 'success', {
        processed_count: processed_count,
        error_count: error_count,
        duration: duration.round(2)
      })
    end
    
    # Broadcast subscriber updates if we processed any data
    broadcast_subscriber_updates if processed_count > 0
  end

  private

  def broadcast_subscriber_updates
    begin
      # Broadcast subscriber updates to all users with YouTube subscriptions
      Rails.logger.info "[LiveSubscribers] 📡 Broadcasting subscriber updates via ActionCable"
      
      # Find all users with active YouTube subscriptions
      user_ids = Subscription.where(platform: 'youtube', active: true)
                           .distinct
                           .pluck(:user_id)
      
      user_ids.each do |user_id|
        # Get all active subscriptions for this user
        subscriptions = Subscription.where(user_id: user_id, platform: 'youtube', active: true)
        
        subscriptions.each do |subscription|
          # Use the live subscriber data we just fetched (from subscription model)
          kpi_data = {
            subscribers: subscription.current_subscriber_count || 0,
            daily_subscriber_gain: subscription.daily_subscriber_gain || 0,
            daily_subscriber_loss: subscription.daily_subscriber_loss || 0,
            hourly_velocity: subscription.hourly_subscriber_velocity || 0.0,
            last_updated_at: subscription.subscriber_count_updated_at&.iso8601 || Time.current.iso8601
          }
          
          # Broadcast KPI update (active method, not deprecated)
          DataSyncChannel.broadcast_kpi_update(user_id, subscription.id, kpi_data)
          Rails.logger.info "[LiveSubscribers] 📡 Broadcasted KPI update to user #{user_id} for subscription #{subscription.id}"
        end
      end
      
    rescue => e
      Rails.logger.warn "[LiveSubscribers] ⚠️ Failed to broadcast updates: #{e.message}"
    end
  end
end