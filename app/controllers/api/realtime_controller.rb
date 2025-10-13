# API endpoints for HTTP polling replacement of ActionCable
# Provides data that was previously sent via ActionCable broadcasts
class Api::RealtimeController < ApplicationController
  before_action :authenticate_user!
  skip_before_action :verify_authenticity_token
  
  # GET /api/realtime/charts
  # Returns chart data for the specified time range and channels
  def charts
    timeframe = params[:timeRange] || params[:time_range] || '28'
    channels = parse_channels_param
    
    Rails.logger.info "[API::Realtime] Charts request - user: #{current_user&.id}, timeframe: #{timeframe}, channels: #{channels&.join(',')}"
    Rails.logger.info "[API::Realtime] Request params: #{params.inspect}"
    
    data = fetch_chart_data(timeframe.to_i, channels)
    Rails.logger.info "[API::Realtime] Returning #{data[:metrics]&.count || 0} metrics, #{data[:summary][:total_views]} total views"
    
    render json: {
      success: true,
      data: data,
      timeframe: timeframe,
      channels: channels,
      cached_at: Time.current
    }
  rescue => e
    Rails.logger.error "[API::Realtime] Charts error: #{e.message}"
    render json: { 
      success: false,
      error: 'Failed to load chart data',
      message: e.message 
    }, status: 500
  end

  # GET /api/realtime/kpis
  # Returns KPI data (views, subscribers, revenue, watch time)
  def kpis
    Rails.logger.info "[API::Realtime] KPIs request for user #{current_user.id}"
    
    data = fetch_kpi_data
    
    render json: {
      data: data,
      cached_at: Time.current,
      status: 'success'
    }
  rescue => e
    Rails.logger.error "[API::Realtime] KPIs error: #{e.message}"
    render json: { 
      error: 'Failed to load KPI data', 
      status: 'error',
      message: e.message 
    }, status: 500
  end

  # GET /api/realtime/videos
  # Returns recent videos data
  def videos
    limit = params[:limit] || 20
    
    Rails.logger.info "[API::Realtime] Videos request for user #{current_user.id}, limit: #{limit}"
    
    data = fetch_videos_data(limit.to_i)
    
    render json: {
      data: data,
      cached_at: Time.current,
      status: 'success'
    }
  rescue => e
    Rails.logger.error "[API::Realtime] Videos error: #{e.message}"
    render json: { 
      error: 'Failed to load videos data', 
      status: 'error',
      message: e.message 
    }, status: 500
  end

  # GET /api/realtime/data_status
  # Returns data availability status for the current user
  def data_status
    render json: {
      has_data: current_user.youtube_daily_metrics.exists?,
      ready: current_user.youtube_daily_metrics.where('created_at > ?', 5.minutes.ago).exists?,
      last_update: current_user.youtube_daily_metrics.maximum(:created_at)
    }
  rescue => e
    Rails.logger.error "[API::Realtime] Data status error: #{e.message}"
    render json: { 
      error: 'Failed to load data status', 
      status: 'error',
      message: e.message 
    }, status: 500
  end

  # GET /api/realtime/job_status
  # Returns current background job status for progress tracking
  def job_status
    Rails.logger.info "[API::Realtime] 🎯 PRIORITY job status request for user #{current_user.id}"
    
    job_data = get_active_jobs_for_user
    critical_jobs = job_data[:critical_jobs]
    background_jobs = job_data[:background_jobs]
    subscriptions = current_user.subscriptions.active.where(platform: 'youtube')
    
    # Check if user has any subscriptions
    if subscriptions.empty?
      Rails.logger.info "[API::Realtime] No YouTube subscriptions - needs auth"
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
    critical_jobs_complete = critical_jobs.empty?
    
    if critical_jobs_complete
      # Check if we actually have data in the database
      total_metrics = YoutubeDailyMetric.joins(:subscription)
                                       .where(subscriptions: { id: subscriptions.pluck(:id) })
                                       .where('analytics_date >= ?', 28.days.ago)
                                       .count
      has_data = total_metrics > 0
      Rails.logger.info "[API::Realtime] ✅ CRITICAL COMPLETE: #{total_metrics} metrics found - CHART READY!"
      
      # 🎬 BACKGROUND JOBS: May still be running for UI enhancements
      background_jobs_running = background_jobs.any?
      
      render json: {
        has_active_jobs: background_jobs_running,        # Only background jobs matter now
        job_count: background_jobs.count,                # Only count background jobs
        jobs_complete: true,                             # ✅ Chart can be displayed!
        critical_jobs_complete: true,                    # ✅ Analytics data ready
        background_jobs_running: background_jobs_running, # 🎬 May continue in background
        has_data: has_data,
        needs_auth: false,
        critical_job_count: 0,                           # Critical jobs done
        background_job_count: background_jobs.count,     # Background jobs count
        subscriptions_needing_jobs: 0,                   # Critical jobs done
        jobs: background_jobs.map { |job| format_job_status(job) },  # Only show background jobs
        overall_progress: 100,                           # Chart progress is complete
        progress_percentage: 100,                        # Critical progress is 100%
        cached_at: Time.current,
        status: 'success',
        message: "Chart ready! #{background_jobs.count} background jobs running"
      }
    else
      # 🎯 CRITICAL JOBS STILL RUNNING: Block chart display
      Rails.logger.info "[API::Realtime] 🎯 BLOCKING: #{critical_jobs.count} critical, #{background_jobs.count} background jobs"
      
      all_jobs = critical_jobs + background_jobs
      progress_percentage = calculate_critical_progress(critical_jobs, subscriptions.count)
      
      render json: {
        has_active_jobs: true,
        job_count: all_jobs.count,
        jobs_complete: false,                            # ❌ Critical jobs still running
        critical_jobs_complete: false,                   # 🎯 Analytics still loading
        background_jobs_running: background_jobs.any?,   # 🎬 Background status
        has_data: false,                                 # Can't show chart yet
        needs_auth: false,
        critical_job_count: critical_jobs.count,
        background_job_count: background_jobs.count,
        subscriptions_needing_jobs: subscriptions.count,
        jobs: all_jobs.map { |job| format_job_status(job) },
        overall_progress: progress_percentage,
        progress_percentage: progress_percentage,
        cached_at: Time.current,
        status: 'success',
        message: "Loading analytics... #{critical_jobs.count} critical jobs remaining"
      }
    end
  rescue => e
    Rails.logger.error "[API::Realtime] Job status error: #{e.message}"
    Rails.logger.error "[API::Realtime] Backtrace: #{e.backtrace.first(3).join('\n')}"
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

  def parse_channels_param
    channels_param = params[:channels] || params[:selectedChannels]
    return nil if channels_param.blank?
    
    if channels_param.is_a?(String)
      channels_param.split(',').map(&:strip).reject(&:blank?).map(&:to_i)
    elsif channels_param.is_a?(Array)
      channels_param.map(&:to_i)
    else
      current_user.subscriptions.active.where(platform: 'youtube').pluck(:id)
    end
  end

  def fetch_chart_data(timeframe_days, channel_ids = nil)
    # Use the same logic as the dashboard controller
    subscriptions = current_user.subscriptions.active.where(platform: 'youtube')
    subscriptions = subscriptions.where(id: channel_ids) if channel_ids.present?
    
    if subscriptions.empty?
      return { 
        metrics: [], 
        summary: { total_views: 0, avg_daily_views: 0, period_days: timeframe_days } 
      }
    end
    
    # Query range: full timeframe to include both real AND estimated data
    # YouTube Analytics API provides data up to 2 days ago, but we also have estimated data for recent days
    full_end_date = Date.current
    full_start_date = full_end_date - (timeframe_days - 1).days
    
    Rails.logger.info "[API::Realtime] Full date range: #{full_start_date} to #{full_end_date} (#{timeframe_days} days, including estimated)"
    
    # Fetch ALL metrics from the consolidated table (includes both real and estimated data)
    metrics = YoutubeDailyMetric.joins(:subscription)
                               .where(subscriptions: { id: subscriptions.pluck(:id) })
                               .where(analytics_date: full_start_date..full_end_date)
                               .order(:analytics_date)
    
    # Group by date and sum across all channels, tracking estimated status
    daily_totals = {}
    daily_estimated = {}
    
    metrics.each do |metric|
      date = metric.analytics_date
      daily_totals[date] ||= 0
      daily_totals[date] += (metric.views || 0)
      
      # Mark date as estimated if ANY metric for that date is estimated
      # Check api_status field: 'estimated' or 'missing' indicates estimated data
      is_estimated = metric.api_status.in?(['estimated', 'missing'])
      daily_estimated[date] = true if is_estimated
    end
    
    # Format data for Stimulus controller (expects metrics array)
    metrics_array = []
    
    (full_start_date..full_end_date).each do |date|
      # Get views from our data (includes both real and estimated)
      views_count = daily_totals[date] || 0
      
      # Check if this date has any estimated data
      is_estimated = daily_estimated[date] || false
      
      metrics_array << {
        date: date.strftime('%Y-%m-%d'),
        views: views_count,
        label: date.strftime('%m/%d'),
        estimated: is_estimated
      }
    end
    
    # Log estimated data info
    estimated_count = metrics_array.count { |m| m[:estimated] }
    if estimated_count > 0
      Rails.logger.info "[API::Realtime] 📊 Sending #{estimated_count}/#{metrics_array.length} estimated data points to frontend"
    end
    
    {
      metrics: metrics_array,
      summary: {
        total_views: daily_totals.values.sum,
        avg_daily_views: daily_totals.values.sum / [daily_totals.size, 1].max,
        period_days: timeframe_days,
        estimated_count: estimated_count
      }
    }
  end

  def fetch_kpi_data
    subscriptions = current_user.subscriptions.active.where(platform: 'youtube')
    return default_kpis if subscriptions.empty?
    
    # Get latest metrics
    latest_metrics = YoutubeDailyMetric.joins(:subscription)
                                      .where(subscriptions: { id: subscriptions.pluck(:id) })
                                      .where('analytics_date >= ?', 30.days.ago)
                                      .order(:analytics_date)
    
    total_views = latest_metrics.sum(:views) || 0
    total_subscribers = latest_metrics.sum(:subscribers) || 0
    total_revenue = latest_metrics.sum { |m| m.revenue&.to_f || 0 }
    total_watch_time = latest_metrics.sum(:watch_time_hours) || 0
    
    {
      views: total_views,
      subscribers: total_subscribers,
      revenue: total_revenue.round(2),
      watch_time: total_watch_time.round(1)
    }
  end

  def fetch_videos_data(limit)
    subscriptions = current_user.subscriptions.active.where(platform: 'youtube')
    return [] if subscriptions.empty?
    
    # Get recent videos
    videos = YoutubeVideo.joins(:subscription)
                        .where(subscriptions: { id: subscriptions.pluck(:id) })
                        .order(created_at: :desc)
                        .limit(limit)
    
    videos.map do |video|
      {
        id: video.id,
        title: video.title,
        thumbnail_url: video.thumbnail_url,
        view_count: video.view_count,
        published_at: video.published_at,
        duration: video.duration,
        channel_title: video.subscription&.account_name
      }
    end
  end

  def get_active_jobs_for_user
    # 🎯 PRIORITY-BASED job detection: Critical jobs (analytics) vs Background jobs (videos, subscribers)
    # Critical jobs MUST complete for chart display, background jobs enhance UI but don't block
    user_id = current_user.id
    subscriptions = current_user.subscriptions.active.where(platform: 'youtube')
    
    Rails.logger.info "[API::Realtime] 🎯 Priority job check for user #{user_id}, subscriptions: #{subscriptions.pluck(:id)}"
    
    critical_jobs = []
    background_jobs = []
    
    subscriptions.each do |subscription|
      metrics_count = YoutubeDailyMetric.where(subscription_id: subscription.id).count
      
      # 🎯 CRITICAL JOBS: Analytics data (required for chart display)
      # Use more realistic threshold: 20+ metrics indicates successful analytics fetch
      # (Some days may have no data due to API limits, timezone issues, etc.)
      if subscription.created_at > 5.minutes.ago && metrics_count < 20
        Rails.logger.info "[API::Realtime] 🎯 CRITICAL: Subscription #{subscription.id} missing analytics (#{metrics_count}/20+ expected) - BLOCKING chart display"
        
        critical_jobs << {
          'class' => 'FetchYoutubeAnalyticsJob',
          'args' => [subscription.id],
          'jid' => "critical_analytics_#{subscription.id}",
          'created_at' => subscription.created_at.to_f,
          'job_type' => 'critical'
        }
      elsif subscription.created_at > 5.minutes.ago && metrics_count >= 20
        Rails.logger.info "[API::Realtime] ✅ CRITICAL COMPLETE: Subscription #{subscription.id} has sufficient analytics data (#{metrics_count} metrics) - chart ready!"
      end
      
      # 🎬 BACKGROUND JOBS: Videos (nice to have, but don't block chart)
      if subscription.created_at > 5.minutes.ago
        video_count = YoutubeVideo.where(subscription_id: subscription.id).count
        
        # Assume we expect videos for most channels, but this shouldn't block the chart
        if video_count < 5  # Lower threshold since videos are background
          Rails.logger.info "[API::Realtime] 🎬 BACKGROUND: Subscription #{subscription.id} fetching videos (#{video_count} videos) - not blocking chart"
          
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
        Rails.logger.info "[API::Realtime] 👥 BACKGROUND: Subscription #{subscription.id} may be fetching subscribers - not blocking chart"
        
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
        Rails.logger.info "[API::Realtime] 🎯 CRITICAL RESYNC: Subscription #{subscription.id} recently synced but insufficient data (#{metrics_count} metrics) - BLOCKING chart"
        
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
      Rails.logger.info "[API::Realtime] 🔄 BACKGROUND: Subscription #{subscription.id} recently updated - background activity"
      
      background_jobs << {
        'class' => 'BackgroundSyncJob',
        'args' => [subscription.id],
        'jid' => "background_sync_#{subscription.id}",
        'created_at' => subscription.updated_at.to_f,
        'job_type' => 'background'
      }
    end
    
    Rails.logger.info "[API::Realtime] 🎯 PRIORITY SUMMARY: #{critical_jobs.count} critical, #{background_jobs.count} background jobs"
    
    {
      critical_jobs: critical_jobs,
      background_jobs: background_jobs,
      all_jobs: critical_jobs + background_jobs
    }
  end

  def format_job_status(job)
    {
      id: job['jid'],
      class: job['class'],
      args: job['args'],
      created_at: job['created_at'],
      progress: 0 # Could be enhanced with actual progress tracking
    }
  end

  def calculate_overall_progress(jobs)
    return 100 if jobs.empty?
    
    # Estimate progress based on job types and timing
    # Analytics jobs typically take 10-30 seconds
    # Video fetch jobs take 15-45 seconds  
    # If we have jobs, we're somewhere between 10-80% complete
    
    working_jobs = jobs.select { |job| job.is_a?(Hash) && job['enqueued_at'] }
    return 25 if working_jobs.empty? # Just queued, not started yet
    
    # Calculate rough progress based on how long jobs have been running
    oldest_job_time = working_jobs.map { |job| Time.at(job['enqueued_at'].to_f) }.min
    elapsed_seconds = Time.current - oldest_job_time
    
    # Rough estimate: most YouTube jobs complete within 60 seconds
    progress = [(elapsed_seconds / 60.0 * 80).to_i, 80].min + 10
    [progress, 95].min # Cap at 95% until actually complete
  end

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

  def default_kpis
    {
      views: 0,
      subscribers: 0,
      revenue: 0.0,
      watch_time: 0.0
    }
  end
end