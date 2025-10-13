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
    # Now accepts optional sync_session_id for progress tracking
    def schedule_initial_sync(user_id, subscription_ids, options = {})
      sync_session_id = options[:sync_session_id] || options['sync_session_id']
      Rails.logger.info "[SmartJobManager] Starting initial sync for user #{user_id}, subscriptions: #{subscription_ids}, sync_session: #{sync_session_id}"
      
      # Check if we have cached data - if yes, start background refresh
      # If no cached data, prioritize immediate data fetch
      has_cached_data = check_cached_data_availability(user_id, subscription_ids)
      
      if has_cached_data
        Rails.logger.info "[SmartJobManager] Cached data available - scheduling background refresh"
        schedule_background_refresh(user_id, subscription_ids, options.merge(sync_session_id: sync_session_id))
      else
        Rails.logger.info "[SmartJobManager] No cached data - scheduling immediate fetch"
        schedule_immediate_fetch(user_id, subscription_ids, options.merge(sync_session_id: sync_session_id))
      end
      
      # Always broadcast initial status
      broadcast_sync_status(user_id, 'started', subscription_ids.size)
    end
    
    # Schedule jobs for immediate execution (new connections)
    def schedule_immediate_fetch(user_id, subscription_ids, options = {})
      Rails.logger.info "[SmartJobManager] 🚀 Starting PRIORITY-BASED sequential job execution for #{subscription_ids.size} subscriptions"

      # Start with the FIRST subscription immediately (no delay)
      first_subscription = subscription_ids.first
      if first_subscription
        Rails.logger.info "[SmartJobManager] 🎯 Starting with highest priority job for subscription #{first_subscription}"

        # Start the priority job chain for the first subscription
        chain_options = {
          'remaining_subscriptions' => subscription_ids[1..-1] || [], # Queue for next subscriptions
          'total_subscriptions' => subscription_ids.size,
          'current_index' => 0
        }
        chain_options['sync_session_id'] = options[:sync_session_id] || options['sync_session_id'] if options[:sync_session_id] || options['sync_session_id']
        
        start_priority_job_chain(first_subscription, user_id, chain_options)
      end
    end

    # Start priority-based job chain for a subscription
    def start_priority_job_chain(subscription_id, user_id, options = {})
      Rails.logger.info "[SmartJobManager] 🔗 Starting priority job chain for subscription #{subscription_id}"

      # Start with highest priority job (Analytics) - NO DELAY
      job_options = {
        'priority' => 'high',
        'chain_next' => true,
        'user_id' => user_id,
        'job_sequence' => ['FetchYoutubeAnalyticsJob', 'FetchYoutubeVideosJob', 'FetchLiveSubscribersJob'],
        'current_step' => 0,
        'remaining_subscriptions' => options['remaining_subscriptions'] || [],
        'total_subscriptions' => options['total_subscriptions'] || 1,
        'current_subscription_index' => options['current_index'] || 0,
        'start_time' => Time.current.to_i
      }
      job_options['sync_session_id'] = options['sync_session_id'] if options['sync_session_id']
      
      FetchYoutubeAnalyticsJob.perform_async(subscription_id, job_options)
    end
    
    # Schedule background refresh (when cached data exists)
    def schedule_background_refresh(user_id, subscription_ids, options = {})
      sync_session_id = options[:sync_session_id] || options['sync_session_id']
      # Use longer delays for background refresh to be less aggressive
      subscription_ids.each_with_index do |subscription_id, index|
        delay = (index * 5) + 30 # Start after 30 seconds, then every 5 seconds
        
        Rails.logger.info "[SmartJobManager] Scheduling background refresh for subscription #{subscription_id} with #{delay}s delay"
        
        job_options = {
          'priority' => 'background',
          'chain_next' => true,
          'user_id' => user_id
        }
        job_options['sync_session_id'] = sync_session_id if sync_session_id
        
        FetchYoutubeAnalyticsJob.perform_in(delay.seconds, subscription_id, job_options)
      end
    end
    
    # Chain the next job in sequence after current job completes
    def chain_next_job(completed_job_class, subscription_id, user_id, options = {})
      job_sequence = options['job_sequence'] || determine_job_sequence(completed_job_class)
      current_step = options['current_step'] || 0
      next_step = current_step + 1

      Rails.logger.info "[SmartJobManager] 🔗 Processing step #{current_step + 1}/#{job_sequence.size} for subscription #{subscription_id}"

      if next_step < job_sequence.size
        # More jobs in this subscription's sequence
        next_job_class = job_sequence[next_step]

        Rails.logger.info "[SmartJobManager] ➡️ Chaining #{next_job_class} (step #{next_step + 1}) after #{completed_job_class}"

        # Execute next job in sequence immediately with correct arguments
        if next_job_class == 'YoutubeViewSnapshotJob'
          # YoutubeViewSnapshotJob only accepts user_id (not subscription_id)
          next_job_class.constantize.perform_async(user_id)
        elsif next_job_class == 'FetchYoutubeVideosJob'
          # FetchYoutubeVideosJob only accepts subscription_id
          next_job_class.constantize.perform_async(subscription_id)
        elsif next_job_class == 'FetchLiveSubscribersJob'
          # FetchLiveSubscribersJob accepts user_id
          next_job_class.constantize.perform_async(user_id)
        else
          # Other jobs accept subscription_id and options
          next_job_class.constantize.perform_async(subscription_id, {
          'priority' => calculate_job_priority(next_job_class),
          'chain_next' => true,
          'user_id' => user_id,
          'job_sequence' => job_sequence,
          'current_step' => next_step,
          'remaining_subscriptions' => options['remaining_subscriptions'] || [],
          'total_subscriptions' => options['total_subscriptions'] || 1,
          'current_subscription_index' => options['current_subscription_index'] || 0,
          'start_time' => options['start_time'] || Time.current.to_i
          })
        end
      else
        # This subscription's job sequence is complete
        Rails.logger.info "[SmartJobManager] ✅ Subscription #{subscription_id} job sequence completed"

        # Check if there are more subscriptions to process
        remaining_subs = options['remaining_subscriptions'] || []
        if remaining_subs.any?
          next_subscription = remaining_subs.shift
          next_index = (options['current_subscription_index'] || 0) + 1

          Rails.logger.info "[SmartJobManager] 🔄 Moving to next subscription #{next_subscription} (#{next_index + 1}/#{options['total_subscriptions']})"

          # Start job chain for next subscription
          start_priority_job_chain(next_subscription, user_id, {
            'remaining_subscriptions' => remaining_subs,
            'total_subscriptions' => options['total_subscriptions'] || 1,
            'current_index' => next_index
          })
        else
          # All subscriptions completed
          total_time = Time.current.to_i - (options['start_time'] || Time.current.to_i)
          Rails.logger.info "[SmartJobManager] 🎉 All subscriptions processed in #{total_time}s"

          # Broadcast final completion
          broadcast_final_completion(user_id, options['total_subscriptions'] || 1, total_time)
        end
      end
    end

    # Determine the job sequence based on completed job
    def determine_job_sequence(completed_job_class)
      case completed_job_class
      when 'FetchYoutubeAnalyticsJob'
        ['FetchYoutubeAnalyticsJob', 'FetchYoutubeVideosJob', 'FetchLiveSubscribersJob']
      when 'FetchYoutubeVideosJob'
        ['FetchYoutubeVideosJob', 'FetchLiveSubscribersJob']
      else
        []
      end
    end

    # Calculate job priority based on job class
    def calculate_job_priority(job_class)
      case job_class
      when 'FetchYoutubeAnalyticsJob' then 'high'
      when 'FetchYoutubeVideosJob' then 'medium'
      when 'FetchLiveSubscribersJob' then 'low'
      else 'normal'
      end
    end
    
    # Broadcast final completion for all subscriptions
    def broadcast_final_completion(user_id, total_subscriptions, total_time)
      Rails.logger.info "[SmartJobManager] Broadcasting final completion for user #{user_id}"

      DataSyncChannel.broadcast_dashboard_ready(user_id)

      # Broadcast summary
      ActionCable.server.broadcast("data_sync_#{user_id}", {
        type: 'sync_summary',
        total_subscriptions: total_subscriptions,
        total_time_seconds: total_time,
        completed_at: Time.current.iso8601,
        status: 'completed'
      })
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
    
    # Determine the next job in the chain (legacy method - kept for compatibility)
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

    # Handle job chaining with correct arguments (legacy method - kept for compatibility)
    def chain_next_job_legacy(completed_job_class, subscription_id, user_id, options = {})
      next_job_class = determine_next_job(completed_job_class)

      if next_job_class
        Rails.logger.info "[SmartJobManager] Chaining #{next_job_class} after #{completed_job_class} for subscription #{subscription_id}"

        # Execute next job immediately with correct arguments
        if next_job_class == 'YoutubeViewSnapshotJob'
          # YoutubeViewSnapshotJob only accepts user_id (not subscription_id)
          next_job_class.constantize.perform_async(user_id)
        else
          # Other jobs accept subscription_id and options
          next_job_class.constantize.perform_async(subscription_id, {
            'priority' => options['priority'] || 'chained',
            'chain_next' => true,
            'user_id' => user_id,
            'callback_data' => options['callback_data']
          })
        end
      else
        Rails.logger.info "[SmartJobManager] Job chain complete for subscription #{subscription_id}"
        handle_chain_completion(subscription_id, user_id, options)
      end
    end
    
    # Clear cache for a specific subscription
    def clear_subscription_cache(subscription_id)
      # Get user ID for broader cache clearing
      subscription = Subscription.find_by(id: subscription_id)
      user_id = subscription&.user_id

      # Clear subscription-specific cache
      cache_patterns = [
        "youtube_metrics_#{subscription_id}_*",
        "dashboard_kpis_*_#{subscription_id}",
        "youtube_analytics_#{subscription_id}_*"
      ]

      cache_patterns.each do |pattern|
        Rails.cache.delete_matched(pattern)
      end

      # Also clear user-level cache to ensure dashboard gets fresh data
      if user_id
        clear_user_cache(user_id)
      end

      Rails.logger.info "[SmartJobManager] 🧹 Cleared cache for subscription #{subscription_id}"
    end

    # Clear all user cache when real data arrives
    def clear_user_cache(user_id)
      cache_patterns = [
        "dashboard_instant_#{user_id}_*",
        "dashboard_kpis_#{user_id}*",
        "kpi_data_#{user_id}*",
        "chart_data_#{user_id}*",
        "platform_stats_#{user_id}*",
        "top_videos_#{user_id}*"
      ]

      cache_patterns.each do |pattern|
        Rails.cache.delete_matched(pattern)
      end

      Rails.logger.info "[SmartJobManager] 🧹 Cleared user cache for user #{user_id} - real data available"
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
