class FetchLiveSubscribersJob
  include Sidekiq::Worker
  sidekiq_options queue: :default

  def perform
    Rails.logger.info "[LiveSubscribers] 🔴 Starting live subscriber fetch job"
    
    start_time = Time.current
    processed_count = 0
    error_count = 0
    
    begin
      # Find all active YouTube subscriptions
      youtube_subscriptions = Subscription.joins(:user)
                                         .where(platform: 'youtube', active: true)
                                         .where.not(channel_id: [nil, ''])
      
      Rails.logger.info "[LiveSubscribers] 📊 Found #{youtube_subscriptions.count} YouTube subscriptions to process"
      
      youtube_subscriptions.find_each do |subscription|
        begin
          # Skip if subscription doesn't have valid tokens
          unless subscription.auth_token.present?
            Rails.logger.warn "[LiveSubscribers] ⚠️ Skipping subscription #{subscription.id} - no valid auth token"
            next
          end
          
          # Fetch live subscriber metrics
          YoutubeAnalyticsService.fetch_live_subscriber_metrics(subscription)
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
    end
    
    duration = Time.current - start_time
    
    Rails.logger.info "[LiveSubscribers] ✅ Job completed in #{duration.round(2)}s"
    Rails.logger.info "[LiveSubscribers] 📊 Processed: #{processed_count}, Errors: #{error_count}"
    
    # Broadcast update to connected clients (optional - for real-time updates)
    broadcast_subscriber_updates if processed_count > 0
  end

  private

  def broadcast_subscriber_updates
    begin
      # Broadcast to ActionCable for real-time updates
      Rails.logger.info "[LiveSubscribers] 📡 Broadcasting subscriber updates"
      ActionCable.server.broadcast('dashboard_updates', {
        type: 'subscriber_update',
        timestamp: Time.current.iso8601,
        next_run: (Time.current + 15.minutes).iso8601,
        message: 'Live subscribers updated'
      })
      
      # Also broadcast specifically for countdown timer reset
      ActionCable.server.broadcast('subscriber_countdown', {
        type: 'job_completed',
        timestamp: Time.current.iso8601,
        next_run: (Time.current + 15.minutes).iso8601
      })
    rescue => e
      Rails.logger.warn "[LiveSubscribers] ⚠️ Failed to broadcast updates: #{e.message}"
    end
  end
end