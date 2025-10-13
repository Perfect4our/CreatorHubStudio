# Dashboard::JobTracking
# Concern for handling background job status tracking and progress calculation
# Extracted from PagesController to improve code organization and maintainability
#
# This module provides methods to:
# - Track critical jobs (analytics data - required for charts)
# - Track background jobs (videos, subscribers - nice to have)
# - Calculate job progress and completion status
# - Determine dashboard readiness based on job completion

module Dashboard
  module JobTracking
    extend ActiveSupport::Concern
    
    # GET /dashboard/job_status
    # Returns current background job status for polling system
    def job_status
      Rails.logger.info "[Dashboard] 🎯 PRIORITY job status request for user #{current_user.id}"
      
      job_data = get_active_jobs_for_user
      critical_jobs = job_data[:critical_jobs]
      background_jobs = job_data[:background_jobs]
      subscriptions = current_user.subscriptions.active.where(platform: 'youtube')
      
      # Check if user has any subscriptions
      if subscriptions.empty?
        Rails.logger.info "[Dashboard] No YouTube subscriptions - needs auth"
        render json: {
          has_active_jobs: false,
          job_count: 0,
          jobs_complete: true,
          critical_jobs_complete: true,
          background_jobs_running: false,
          has_data: false,
          needs_auth: true,
          subscriptions_needing_jobs: 0,
          cached_at: Time.current,
          status: 'success'
        }
        return
      end
      
      # 🎯 CRITICAL JOBS: Must complete for chart display
      critical_complete = critical_jobs.empty?
      
      # Check if we actually have data in the database
      total_metrics = YoutubeDailyMetric.joins(:subscription)
                                       .where(subscriptions: { id: subscriptions.pluck(:id) })
                                       .where('analytics_date >= ?', 28.days.ago)
                                       .count
      has_data = total_metrics > 0
      
      # Get last update timestamp for readiness calculation
      last_update = YoutubeDailyMetric.joins(:subscription)
                                      .where(subscriptions: { id: subscriptions.pluck(:id) })
                                      .maximum(:updated_at) || subscriptions.maximum(:last_synced_at)
      
      # Compute unified readiness
      readiness = compute_dashboard_readiness(
        has_data: has_data,
        last_update: last_update,
        critical_jobs_complete: critical_complete,
        freshness_minutes: 15
      )
      
      # Log once when ready flips to true
      if readiness[:ready] && !Rails.cache.read("dashboard_ready_logged_#{current_user.id}")
        Rails.logger.info("[Dashboard] ✅ READY true for user=#{current_user.id} last_update=#{last_update&.iso8601} has_data=#{has_data} critical_complete=#{critical_complete}")
        Rails.cache.write("dashboard_ready_logged_#{current_user.id}", true, expires_in: 10.minutes)
      end
      
      all_jobs = critical_jobs + background_jobs
      progress_percentage = if critical_complete
        100
      else
        calculate_critical_progress(critical_jobs, subscriptions.count)
      end
      
      payload = {
        has_active_jobs: all_jobs.present?,
        job_count: all_jobs.count,
        jobs_complete: (critical_complete && background_jobs.blank?),
        critical_jobs_complete: critical_complete,
        background_jobs_running: background_jobs.any?,
        has_data: has_data,
        last_update: last_update&.iso8601,
        # NEW: Unified readiness flags
        ready: readiness[:ready],
        ready_since: readiness[:ready_since],
        freshness_minutes: readiness[:freshness_minutes],
        needs_auth: false,
        critical_job_count: critical_jobs.count,
        background_job_count: background_jobs.count,
        subscriptions_needing_jobs: subscriptions.count,
        jobs: all_jobs.map { |job| format_job_status(job) },
        overall_progress: progress_percentage,
        progress_percentage: progress_percentage,
        cached_at: Time.current,
        status: 'success',
        message: readiness[:ready] ? "Analytics ready" : "Loading analytics... #{critical_jobs.count} critical jobs remaining"
      }
      
      render json: payload
    rescue => e
      Rails.logger.error "[Dashboard] Job status error: #{e.message}"
      Rails.logger.error "[Dashboard] Backtrace: #{e.backtrace.first(3).join('\n')}"
      render json: { 
        error: 'Failed to load job status', 
        status: 'error',
        message: e.message,
        has_active_jobs: false,
        jobs_complete: true,
        critical_jobs_complete: true,
        background_jobs_running: false,
        has_data: false
      }, status: 500
    end

    private

    # Detect active jobs for the current user's subscriptions
    # Returns critical jobs (analytics) and background jobs (videos, subscribers)
    def get_active_jobs_for_user
      # 🎯 PRIORITY-BASED job detection: Critical jobs (analytics) vs Background jobs (videos, subscribers)
      # Critical jobs MUST complete for chart display, background jobs enhance UI but don't block
      user_id = current_user.id
      subscriptions = current_user.subscriptions.active.where(platform: 'youtube')
      
      Rails.logger.info "[Dashboard] 🎯 Priority job check for user #{user_id}, subscriptions: #{subscriptions.pluck(:id)}"
      
      critical_jobs = []
      background_jobs = []
      
      subscriptions.each do |subscription|
        metrics_count = YoutubeDailyMetric.where(subscription_id: subscription.id).count
        
        # 🎯 CRITICAL JOBS: Analytics data (required for chart display)
        # Use more realistic threshold: 20+ metrics indicates successful analytics fetch
        # (Some days may have no data due to API limits, timezone issues, etc.)
        if subscription.created_at > 5.minutes.ago && metrics_count < 20
          Rails.logger.info "[Dashboard] 🎯 CRITICAL: Subscription #{subscription.id} missing analytics (#{metrics_count}/20+ expected) - BLOCKING chart display"
          
          critical_jobs << {
            'class' => 'FetchYoutubeAnalyticsJob',
            'args' => [subscription.id],
            'jid' => "critical_analytics_#{subscription.id}",
            'created_at' => subscription.created_at.to_f,
            'job_type' => 'critical'
          }
        elsif subscription.created_at > 5.minutes.ago && metrics_count >= 20
          Rails.logger.info "[Dashboard] ✅ CRITICAL COMPLETE: Subscription #{subscription.id} has sufficient analytics data (#{metrics_count} metrics) - chart ready!"
        end
        
        # 🎬 BACKGROUND JOBS: Videos (nice to have, but don't block chart)
        if subscription.created_at > 5.minutes.ago
          video_count = YoutubeVideo.where(subscription_id: subscription.id).count
          
          # Assume we expect videos for most channels, but this shouldn't block the chart
          if video_count < 5  # Lower threshold since videos are background
            Rails.logger.info "[Dashboard] 🎬 BACKGROUND: Subscription #{subscription.id} fetching videos (#{video_count} videos) - not blocking chart"
            
            background_jobs << {
              'class' => 'FetchYoutubeVideosJob',
              'args' => [subscription.id],
              'jid' => "background_videos_#{subscription.id}",
              'created_at' => subscription.created_at.to_f,
              'job_type' => 'background'
            }
          end
        end
        
        # 👥 BACKGROUND JOBS: Subscribers (nice to have, but don't block chart)
        if subscription.created_at > 5.minutes.ago
          Rails.logger.info "[Dashboard] 👥 BACKGROUND: Subscription #{subscription.id} may be fetching subscribers - not blocking chart"
          
          background_jobs << {
            'class' => 'FetchLiveSubscribersJob',
            'args' => [subscription.id],
            'jid' => "background_subscribers_#{subscription.id}",
            'created_at' => subscription.created_at.to_f,
            'job_type' => 'background'
          }
        end
        
        # Handle recently synced but incomplete data (critical)
        if subscription.last_synced_at && subscription.last_synced_at > 2.minutes.ago && subscription.created_at <= 5.minutes.ago && metrics_count < 10
          Rails.logger.info "[Dashboard] 🎯 CRITICAL RESYNC: Subscription #{subscription.id} recently synced but insufficient data (#{metrics_count} metrics) - BLOCKING chart"
          
          critical_jobs << {
            'class' => 'FetchYoutubeAnalyticsJob',
            'args' => [subscription.id],
            'jid' => "critical_resync_#{subscription.id}",
            'created_at' => subscription.last_synced_at.to_f,
            'job_type' => 'critical'
          }
        end
      end
      
      # Recent subscription updates indicate ongoing background activity
      recent_updates = subscriptions.where('updated_at > ?', 2.minutes.ago)
      recent_updates.each do |subscription|
        Rails.logger.info "[Dashboard] 🔄 BACKGROUND: Subscription #{subscription.id} recently updated - background activity"
        
        background_jobs << {
          'class' => 'BackgroundSyncJob',
          'args' => [subscription.id],
          'jid' => "background_sync_#{subscription.id}",
          'created_at' => subscription.updated_at.to_f,
          'job_type' => 'background'
        }
      end
      
      Rails.logger.info "[Dashboard] 🎯 PRIORITY SUMMARY: #{critical_jobs.count} critical, #{background_jobs.count} background jobs"
      
      {
        critical_jobs: critical_jobs,
        background_jobs: background_jobs,
        all_jobs: critical_jobs + background_jobs
      }
    end
    
    # Format job data for JSON response
    def format_job_status(job)
      {
        id: job['jid'],
        class: job['class'],
        args: job['args'],
        created_at: job['created_at'],
        progress: 0 # Could be enhanced with actual progress tracking
      }
    end

    # Calculate overall progress based on all active jobs
    def calculate_overall_progress(jobs)
      return 100 if jobs.empty?
      
      # Estimate progress based on job types and timing
      working_jobs = jobs.select { |job| job.is_a?(Hash) && job['enqueued_at'] }
      return 25 if working_jobs.empty? # Just queued, not started yet
      
      # Calculate rough progress based on how long jobs have been running
      oldest_job_time = working_jobs.map { |job| Time.at(job['enqueued_at'].to_f) }.min
      elapsed_seconds = Time.current - oldest_job_time
      
      # Rough estimate: most YouTube jobs complete within 60 seconds
      progress = [(elapsed_seconds / 60.0 * 80).to_i, 80].min + 10
      [progress, 95].min # Cap at 95% until actually complete
    end

    # Estimate completion time for active jobs
    def estimate_completion_time(jobs)
      return nil if jobs.empty?
      
      # Estimate based on typical job completion times
      analytics_jobs = jobs.count { |job| job['class']&.include?('Analytics') }
      video_jobs = jobs.count { |job| job['class']&.include?('Videos') }
      
      # Analytics: ~20 seconds, Videos: ~30 seconds  
      estimated_seconds = (analytics_jobs * 20) + (video_jobs * 30) + (jobs.count * 5)
      
      # Add some buffer and return future time
      (estimated_seconds + 10).seconds.from_now
    end
    
    # Calculate progress percentage based on expected vs remaining jobs
    def calculate_progress_percentage(jobs, subscription_count)
      return 100 if jobs.empty?
      
      # Count unique job types to avoid duplicates in synthetic detection
      analytics_jobs = jobs.count { |job| job['class']&.include?('Analytics') }
      video_jobs = jobs.count { |job| job['class']&.include?('Videos') }
      other_jobs = jobs.count { |job| !job['class']&.include?('Analytics') && !job['class']&.include?('Videos') }
      
      # Expected: 1 Analytics + 1 Videos per subscription
      expected_analytics = subscription_count
      expected_videos = subscription_count
      total_expected = expected_analytics + expected_videos
      
      # Calculate completion based on what's missing
      remaining_analytics = [analytics_jobs, expected_analytics].min
      remaining_videos = [video_jobs, expected_videos].min
      total_remaining = remaining_analytics + remaining_videos + other_jobs
      
      if total_remaining >= total_expected
        return 10  # Just started
      end
      
      completed = total_expected - total_remaining
      percentage = (completed.to_f / total_expected * 100).to_i
      
      [percentage, 95].min  # Cap at 95% until fully complete
    end

    # Calculate progress specifically for critical jobs (analytics only)
    # This determines when the dashboard chart can be displayed
    def calculate_critical_progress(critical_jobs, total_subscriptions)
      return 100 if critical_jobs.empty?
      
      # 🎯 Only count analytics jobs as critical for chart display
      analytics_jobs_remaining = critical_jobs.count { |job| job['class']&.include?('Analytics') }
      expected_analytics_jobs = total_subscriptions
      
      completed_analytics = expected_analytics_jobs - analytics_jobs_remaining
      
      if expected_analytics_jobs == 0
        return 100
      end
      
      progress = (completed_analytics.to_f / expected_analytics_jobs * 100).round
      
      # Ensure we show meaningful progress (at least 15% if any work is happening)
      if analytics_jobs_remaining > 0 && progress < 15
        progress = 15
      end
      
      [progress, 95].min
    end
  end
end

