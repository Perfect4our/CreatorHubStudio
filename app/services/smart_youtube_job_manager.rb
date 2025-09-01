# Smart YouTube Job Manager
# Handles intelligent job chaining and scheduling for optimal UX
# Eliminates fixed delays and provides instant data loading

class SmartYoutubeJobManager
  include ActiveSupport::Configurable
  
  # Job execution priorities (lower number = higher priority)
  JOB_PRIORITIES = {
    'FetchYoutubeAnalyticsJob' => 1,      # Highest priority - core analytics data
    'YoutubeViewSnapshotJob' => 2,        # Medium priority - snapshot creation
    'FetchYoutubeVideosJob' => 3,         # Lower priority - video metadata
    'GenerateDailyViewTrackingJob' => 4   # Lowest priority - tracking data
  }.freeze
  
  # Maximum concurrent jobs per user to prevent API rate limiting
  MAX_CONCURRENT_JOBS_PER_USER = 3
  
  class << self
    # Main entry point: Smart job scheduling for new connections
    def schedule_initial_sync(user_id, subscription_ids, options = {})
      Rails.logger.info "[SmartJobManager] Starting initial sync for user #{user_id}, subscriptions: #{subscription_ids}"
      
      # Check if we have cached data - if yes, start background refresh
      # If no cached data, prioritize immediate data fetch
      has_cached_data = check_cached_data_availability(user_id, subscription_ids)
      
      if has_cached_data
        Rails.logger.info "[SmartJobManager] Cached data available - scheduling background refresh"
        schedule_background_refresh(user_id, subscription_ids)
      else
        Rails.logger.info "[SmartJobManager] No cached data - scheduling immediate fetch"
        schedule_immediate_fetch(user_id, subscription_ids, options)
      end
      
      # Always broadcast initial status
      broadcast_sync_status(user_id, 'started', subscription_ids.size)
    end
    
    # Schedule jobs for immediate execution (new connections)
    def schedule_immediate_fetch(user_id, subscription_ids, options = {})
      # Start with highest priority job immediately
      subscription_ids.each_with_index do |subscription_id, index|
        # Stagger jobs by 2 seconds to prevent API rate limiting
        delay = index * 2
        
        Rails.logger.info "[SmartJobManager] Scheduling immediate analytics fetch for subscription #{subscription_id} with #{delay}s delay"
        
        # Chain jobs intelligently: Analytics -> Snapshot -> Videos -> Tracking
        FetchYoutubeAnalyticsJob.perform_in(delay.seconds, subscription_id, {
          'priority' => 'immediate',
          'chain_next' => true,
          'user_id' => user_id,
          'callback_data' => {
            'total_subscriptions' => subscription_ids.size,
            'current_index' => index
          }
        })
      end
    end
    
    # Schedule background refresh (when cached data exists)
    def schedule_background_refresh(user_id, subscription_ids)
      # Use longer delays for background refresh to be less aggressive
      subscription_ids.each_with_index do |subscription_id, index|
        delay = (index * 5) + 30 # Start after 30 seconds, then every 5 seconds
        
        Rails.logger.info "[SmartJobManager] Scheduling background refresh for subscription #{subscription_id} with #{delay}s delay"
        
        FetchYoutubeAnalyticsJob.perform_in(delay.seconds, subscription_id, {
          'priority' => 'background',
          'chain_next' => true,
          'user_id' => user_id
        })
      end
    end
    
    # Chain the next job in sequence after current job completes
    def chain_next_job(completed_job_class, subscription_id, user_id, options = {})
      next_job_class = determine_next_job(completed_job_class)
      
      if next_job_class
        Rails.logger.info "[SmartJobManager] Chaining #{next_job_class} after #{completed_job_class} for subscription #{subscription_id}"
        
        # Execute next job immediately (no delay)
        next_job_class.constantize.perform_async(subscription_id, {
          'priority' => options['priority'] || 'chained',
          'chain_next' => true,
          'user_id' => user_id,
          'callback_data' => options['callback_data']
        })
      else
        Rails.logger.info "[SmartJobManager] Job chain complete for subscription #{subscription_id}"
        handle_chain_completion(subscription_id, user_id, options)
      end
    end
    
    # Handle completion of entire job chain
    def handle_chain_completion(subscription_id, user_id, options = {})
      Rails.logger.info "[SmartJobManager] All jobs completed for subscription #{subscription_id}"
      
      # Clear cache to ensure fresh data
      clear_subscription_cache(subscription_id)
      
      # Broadcast completion to frontend
      broadcast_subscription_complete(user_id, subscription_id)
      
      # Check if all subscriptions for this user are complete
      callback_data = options[:callback_data] || {}
      if callback_data[:total_subscriptions] && callback_data[:current_index]
        completed_count = Rails.cache.increment("completed_subscriptions_#{user_id}", 1)
        
        if completed_count >= callback_data[:total_subscriptions]
          Rails.logger.info "[SmartJobManager] All subscriptions completed for user #{user_id}"
          broadcast_sync_status(user_id, 'completed', callback_data[:total_subscriptions])
          Rails.cache.delete("completed_subscriptions_#{user_id}")
        end
      end
    end
    
    # Check if user has cached data available
    def check_cached_data_availability(user_id, subscription_ids)
      subscription_ids.any? do |subscription_id|
        cache_key = "youtube_metrics_#{subscription_id}_recent"
        Rails.cache.exist?(cache_key)
      end
    end
    
    # Determine the next job in the chain
    def determine_next_job(completed_job_class)
      job_chain = [
        'FetchYoutubeAnalyticsJob',
        'YoutubeViewSnapshotJob', 
        'FetchYoutubeVideosJob',
        'GenerateDailyViewTrackingJob'
      ]
      
      current_index = job_chain.index(completed_job_class)
      return nil unless current_index
      
      next_index = current_index + 1
      return nil if next_index >= job_chain.size
      
      job_chain[next_index]
    end
    
    # Clear cache for a specific subscription
    def clear_subscription_cache(subscription_id)
      cache_patterns = [
        "youtube_metrics_#{subscription_id}_*",
        "dashboard_kpis_*_#{subscription_id}",
        "youtube_analytics_#{subscription_id}_*"
      ]
      
      cache_patterns.each do |pattern|
        Rails.cache.delete_matched(pattern)
      end
    end
    
    # Broadcast sync status to frontend via ActionCable
    def broadcast_sync_status(user_id, status, subscription_count = 0)
      ActionCable.server.broadcast(
        "data_sync_#{user_id}",
        {
          'event' => 'sync_status_update',
          'status' => status,
          'subscription_count' => subscription_count,
          'timestamp' => Time.current.iso8601
        }
      )
    end

    # Broadcast individual subscription completion
    def broadcast_subscription_complete(user_id, subscription_id)
      ActionCable.server.broadcast(
        "data_sync_#{user_id}",
        {
          'event' => 'subscription_complete',
          'subscription_id' => subscription_id,
          'timestamp' => Time.current.iso8601
        }
      )
    end
    
    # Get current job queue status for a user
    def get_queue_status(user_id)
      require 'sidekiq/api'
      
      queue = Sidekiq::Queue.new('default')
      user_jobs = queue.select do |job|
        job.args.any? { |arg| arg.is_a?(Hash) && arg['user_id'] == user_id }
      end
      
      {
        queued_jobs: user_jobs.size,
        job_types: user_jobs.map(&:klass).uniq,
        estimated_completion: user_jobs.size * 10 # Rough estimate: 10 seconds per job
      }
    end
    
    # Emergency: Clear all jobs for a user (if something goes wrong)
    def clear_user_jobs(user_id)
      require 'sidekiq/api'
      cleared_count = 0
      
      [Sidekiq::Queue.new, Sidekiq::RetrySet.new, Sidekiq::ScheduledSet.new].each do |queue|
        queue.each do |job|
          if job.args.any? { |arg| arg.is_a?(Hash) && arg['user_id'] == user_id }
            Rails.logger.info "[SmartJobManager] Clearing job #{job.jid} for user #{user_id}"
            job.delete
            cleared_count += 1
          end
        end
      end
      
      Rails.logger.info "[SmartJobManager] Cleared #{cleared_count} jobs for user #{user_id}"
      cleared_count
    end
  end
end
